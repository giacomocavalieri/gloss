import gleam/erlang/process.{type Selector, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/option.{type Option, None, Some}
import gloss/pin

pub type Event {
  Click
  LongPress
  DoubleClick
  SuperLongPress
}

type InternalEvent {
  PinInterrupt
  WithheldClickTimerExpired(Reference)
  SuperLongPressTimerExpired(Reference)
}

pub fn watch(pin: Int, on_click: fn(Event) -> a) -> Nil {
  // We start listening for interrupts on the button pin
  let assert Ok(_) = pin.listen(pin, pin.RisingAndFalling)
  let self = process.new_subject()
  let inbox =
    pin.interrupt_selector()
    |> process.map_selector(fn(_) { PinInterrupt })
    |> process.select(self)

  start_loop(
    self,
    inbox,
    on_click,
    State(button: NotPressed, withheld_click: None),
  )
}

type State {
  State(button: ButtonState, withheld_click: Option(Reference))
}

type ButtonState {
  NotPressed
  Pressed(timestamp_ms: Int, reference: Reference)
  Released(timestamp_ms: Int)
}

fn start_loop(
  self: Subject(InternalEvent),
  inbox: Selector(InternalEvent),
  on_click: fn(Event) -> a,
  state: State,
) -> Nil {
  case process.selector_receive_forever(inbox) {
    PinInterrupt -> {
      let now = monotonic_ms()
      let state = update_button_state(self, now, state, on_click)
      start_loop(self, inbox, on_click, state)
    }
    SuperLongPressTimerExpired(timer_reference) ->
      case state.button {
        Pressed(reference:, ..) if reference == timer_reference -> {
          on_click(SuperLongPress)
          start_loop(self, inbox, on_click, state)
        }
        _ -> start_loop(self, inbox, on_click, state)
      }
    WithheldClickTimerExpired(timer_reference) ->
      case state.withheld_click {
        Some(reference) if timer_reference == reference -> {
          let state = State(..state, withheld_click: None)
          on_click(Click)
          start_loop(self, inbox, on_click, state)
        }
        Some(_) | None -> {
          start_loop(self, inbox, on_click, state)
        }
      }
  }
}

fn update_button_state(
  self: Subject(InternalEvent),
  now: Int,
  state: State,
  on_click: fn(Event) -> a,
) -> State {
  case state.button {
    // If the button wasn't pressed, or had already been released, we count it
    // as being pressed.
    Released(timestamp_ms: last) if now - last < 20 -> state
    NotPressed | Released(timestamp_ms: _) -> {
      // When the button becomes pressed we start a timer to check if someone's
      // holding it for a long time.
      let timer_reference = reference.new()
      let event = SuperLongPressTimerExpired(timer_reference)
      process.send_after(self, 3000, event)
      let button = Pressed(timestamp_ms: now, reference: timer_reference)
      State(..state, button:)
    }

    // Sometimes the button ends up in a strange state. We reset it if any
    // interaction happens after 5 seconds from the previous one!
    Pressed(timestamp_ms: last, reference:) if now - last > 5000 -> {
      let button = Pressed(timestamp_ms: now, reference:)
      State(button:, withheld_click: None)
    }
    // Sometimes the board emits a short burst of interrupts when pressing
    // down a button, those are noise and do not correspond to any actual
    // movement of the button. So anything that happens within 10ms of
    // pressing the button down is just ignored.
    Pressed(timestamp_ms: last, ..) if now - last < 20 -> state
    Pressed(timestamp_ms: last, ..) if now - last < 250 ->
      case state.withheld_click {
        // If we were holding onto a click event and a new one takes place
        // that means a double click has happened!
        Some(_) -> {
          on_click(DoubleClick)
          State(button: Released(now), withheld_click: None)
        }
        // Otherwise we hold onto the click event for a little while to see if
        // the user actually intends to perform a double click or not.
        None -> {
          let timer_reference = reference.new()
          let event = WithheldClickTimerExpired(timer_reference)
          process.send_after(self, 300, event)
          State(button: Released(now), withheld_click: Some(timer_reference))
        }
      }
    Pressed(..) -> {
      on_click(LongPress)
      State(button: Released(now), withheld_click: None)
    }
  }
}

@external(erlang, "gloss_ffi", "monotonic_ms")
fn monotonic_ms() -> Int
