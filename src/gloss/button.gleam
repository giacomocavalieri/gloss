import gleam/erlang/process.{type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision
import gleam/result
import gloss/pin

pub type Event {
  Click
  LongPress
  DoubleClick
}

type InternalEvent {
  PinInterrupt
  WithheldClickTimerExpired(Reference)
}

type State {
  State(
    self: Subject(InternalEvent),
    button: ButtonState,
    withheld_click: Option(Reference),
  )
}

pub fn supervised(
  pin: Int,
  on_click: fn(Event) -> a,
) -> supervision.ChildSpecification(Nil) {
  use <- supervision.worker

  actor.new_with_initialiser(500, fn(self) {
    use _ <- result.map(
      pin.listen(pin, pin.RisingAndFalling)
      |> result.replace_error("cannot listen to pin"),
    )

    State(self:, button: NotPressed, withheld_click: None)
    |> actor.initialised
    |> actor.selecting(
      pin.interrupt_selector()
      |> process.map_selector(fn(_) { PinInterrupt })
      |> process.select(self),
    )
  })
  |> actor.on_message(fn(state, message) {
    case message {
      PinInterrupt -> {
        let now = monotonic_ms()
        let state = update_button_state(state.self, now, state, on_click)
        actor.continue(state)
      }
      WithheldClickTimerExpired(timer_reference) ->
        case state.withheld_click {
          Some(reference) if timer_reference == reference -> {
            let state = State(..state, withheld_click: None)
            on_click(Click)
            actor.continue(state)
          }
          Some(_) | None -> {
            actor.continue(state)
          }
        }
    }
  })
  |> actor.start
}

type ButtonState {
  NotPressed
  Pressed(timestamp_ms: Int, reference: Reference)
  Released(timestamp_ms: Int)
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
      let reference = reference.new()
      let button = Pressed(timestamp_ms: now, reference: reference)
      State(..state, button:)
    }

    // Sometimes the button ends up in a strange state. We reset it if any
    // interaction happens after 3 seconds from the previous one!
    Pressed(timestamp_ms: last, reference:) if now - last > 3000 -> {
      let button = Pressed(timestamp_ms: now, reference:)
      State(..state, button:, withheld_click: None)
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
          State(..state, button: Released(now), withheld_click: None)
        }
        // Otherwise we hold onto the click event for a little while to see if
        // the user actually intends to perform a double click or not.
        None -> {
          let reference = reference.new()
          let event = WithheldClickTimerExpired(reference)
          process.send_after(self, 300, event)
          State(..state, button: Released(now), withheld_click: Some(reference))
        }
      }
    Pressed(..) -> {
      on_click(LongPress)
      State(..state, button: Released(now), withheld_click: None)
    }
  }
}

@external(erlang, "gloss_ffi", "monotonic_ms")
fn monotonic_ms() -> Int
