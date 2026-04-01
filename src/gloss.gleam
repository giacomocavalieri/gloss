import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gloss/battery
import gloss/button.{Click, DoubleClick, LongPress}
import gloss/esp
import gloss/menu.{type Menu}
import gloss/posix.{type Directory}
import particle
import particle/effect.{type Effect}
import particle/screen
import particle/ui

const pin_button = 0

// TODO))
// - [ ] go to sleep after some inactive time
//
pub fn start() -> Nil {
  io.println("Booting gloss")
  let assert Ok(file_system) = esp.mount("/dev/partition/by-name/fs", "/user")

  let screen =
    screen.Builder(
      name: process.new_name("screen"),
      miso_pin: -1,
      mosi_pin: 2,
      clock_pin: 3,
      chip_select_pin: 4,
      data_command_pin: 5,
      reset_pin: 6,
      busy_pin: 7,
      power_pin: 45,
      clock_speed_hz: 6_000_000,
      device: screen.HeltecWirelessPaper,
      height: 122,
      width: 250,
    )

  let particle = process.new_name("particle")

  let assert Ok(_) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(particle.supervised(particle, screen, init, update, view))
    |> supervisor.add(
      button.supervised(pin_button, fn(click) {
        process.named_subject(particle)
        |> process.send(UserClickedButton(click))
      }),
    )
    |> supervisor.add(
      battery.supervised(fn(measure) {
        process.named_subject(particle)
        |> process.send(BatteryPercentageMeasured(measure))
      }),
    )
    |> supervisor.start

  process.sleep_forever()
  let assert Ok(_) = esp.unmount(file_system)
  Nil
}

@external(erlang, "atomvm", "random")
fn random() -> Int

type LauncherItem {
  RollD20
  GoToSleep
  Info
}

type Model {
  Model(
    battery_percentage: Int,
    menu: Menu(LauncherItem),
    active_application: Option(Application),
  )
}

type Application {
  D20Roller(outcome: Option(Int))
  Sleeping
  InfoApp(occupied_storage: Option(Result(Int, Nil)))
}

type Message {
  UserClickedButton(button.Event)
  D20Rolled(outcome: Int)
  ComputedOccupiedStorage(bytes: Result(Int, Nil))
  BatteryPercentageMeasured(percentage: Int)
}

fn init() -> #(Model, Effect(message)) {
  let model =
    Model(
      battery_percentage: 100,
      menu: menu.from_list([RollD20, Info, GoToSleep]),
      active_application: None,
    )
  let effect = effect.none()
  #(model, effect)
}

fn update(
  model: Model,
  message: Message,
) -> #(Model, screen.Refresh, Effect(Message)) {
  case model.active_application, message {
    _, BatteryPercentageMeasured(battery_percentage) -> {
      let model = Model(..model, battery_percentage:)
      let refresh = case needs_to_refresh_after_battery_change(model) {
        True -> screen.FastRefresh
        False -> screen.SkipRefresh
      }
      #(model, refresh, effect.none())
    }

    // ---- MAIN LAUNCHER ------------------------------------------------------
    None, UserClickedButton(Click) -> {
      let menu = menu.next(model.menu)
      let model = Model(..model, menu:)
      #(model, screen.FastRefresh, effect.none())
    }
    None, UserClickedButton(DoubleClick) -> {
      #(model, screen.SkipRefresh, effect.none())
    }
    None, UserClickedButton(LongPress) ->
      case menu.selected_item(model.menu) {
        Error(_) -> #(model, screen.FastRefresh, effect.none())
        Ok(RollD20) -> {
          let model = Model(..model, active_application: Some(D20Roller(None)))
          #(model, screen.SkipRefresh, roll_d_20())
        }
        Ok(Info) -> {
          let model = Model(..model, active_application: Some(InfoApp(None)))
          #(model, screen.SkipRefresh, get_occupied_storage_bytes())
        }
        Ok(GoToSleep) -> {
          let model = Model(..model, active_application: Some(Sleeping))
          #(model, screen.FullRefresh, go_to_sleep())
        }
      }

    // ---- D20 APP ------------------------------------------------------------
    // Inside the D20 app, a single click rerolls the dice, while a long press
    // brings me back to the menu.
    Some(D20Roller(_)), UserClickedButton(LongPress) -> {
      #(model, screen.SkipRefresh, effect.none())
    }
    Some(D20Roller(_)), UserClickedButton(DoubleClick) -> {
      let model = Model(..model, active_application: None)
      #(model, screen.FastRefresh, effect.none())
    }
    Some(D20Roller(_)), UserClickedButton(Click) -> {
      #(model, screen.SkipRefresh, roll_d_20())
    }
    Some(D20Roller(old_outcome)), D20Rolled(outcome) -> {
      let active_application = Some(D20Roller(Some(outcome)))
      let model = Model(..model, active_application:)
      let refresh = case old_outcome == Some(outcome) {
        True -> screen.FullRefresh
        False -> screen.FastRefresh
      }
      #(model, refresh, effect.none())
    }
    Some(_), D20Rolled(_) -> #(model, screen.SkipRefresh, effect.none())
    None, D20Rolled(_) -> #(model, screen.SkipRefresh, effect.none())

    // ---- INFO APP -----------------------------------------------------------
    Some(InfoApp(_)), UserClickedButton(Click)
    | Some(InfoApp(_)), UserClickedButton(LongPress)
    -> #(model, screen.SkipRefresh, effect.none())
    Some(InfoApp(_)), UserClickedButton(DoubleClick) -> {
      let model = Model(..model, active_application: None)
      #(model, screen.FastRefresh, effect.none())
    }
    Some(InfoApp(None)), ComputedOccupiedStorage(bytes:) -> {
      let info_app = InfoApp(Some(bytes))
      let model = Model(..model, active_application: Some(info_app))
      #(model, screen.FastRefresh, effect.none())
    }
    _, ComputedOccupiedStorage(_) -> #(model, screen.SkipRefresh, effect.none())

    // ---- SLEEPING APP -------------------------------------------------------
    // When we are sleeping the device is actually always turned off, so we
    // can't really receive any messages.
    Some(Sleeping), UserClickedButton(Click)
    | Some(Sleeping), UserClickedButton(LongPress)
    | Some(Sleeping), UserClickedButton(DoubleClick)
    -> #(model, screen.SkipRefresh, effect.none())
  }
}

fn needs_to_refresh_after_battery_change(model: Model) -> Bool {
  case model.active_application {
    None | Some(D20Roller(..)) -> True
    Some(InfoApp(..)) -> False
    Some(Sleeping) -> False
  }
}

fn go_to_sleep() -> Effect(Message) {
  use _dispatch <- effect.after_paint
  let assert Ok(_) = esp.deep_sleep_gpio_wakeup(0, 0)
  esp.deep_sleep()
}

fn roll_d_20() -> Effect(Message) {
  use dispatch <- effect.from
  let message = D20Rolled(int.absolute_value(random()) % 20 + 1)
  dispatch(message)
}

fn get_occupied_storage_bytes() -> Effect(Message) {
  use dispatch <- effect.from
  dispatch(ComputedOccupiedStorage(bytes: path_size("/user")))
}

fn path_size(path: String) -> Result(Int, Nil) {
  use is_directory <- result.try(posix.is_directory(path))
  case is_directory {
    False -> posix.file_size(path)
    True -> {
      use directory <- result.try(posix.open_directory(path))
      let result = path_size_directory_loop(path, directory, 0)
      use _ <- result.try(posix.close_directory(directory))
      result
    }
  }
}

fn path_size_directory_loop(
  path: String,
  directory: Directory,
  acc: Int,
) -> Result(Int, Nil) {
  case posix.read_directory(directory) {
    Error(_) -> Ok(acc)
    Ok(file) -> {
      use file_size <- result.try(path_size(path <> "/" <> file))
      path_size_directory_loop(path, directory, acc + file_size)
    }
  }
}

fn view(model: Model) -> ui.Element {
  let Model(menu:, battery_percentage:, active_application:) = model
  case active_application {
    None ->
      view_menu(menu, battery_percentage, True)
      |> ui.width(ui.Grow)
      |> with_background(ui.White)

    Some(Sleeping) ->
      view_sleep()
      |> with_background(ui.Black)

    Some(D20Roller(outcome:)) ->
      view_roller(menu, battery_percentage, outcome)
      |> ui.width(ui.Grow)
      |> ui.height(ui.Grow)
      |> with_background(ui.White)

    Some(InfoApp(occupied_storage:)) ->
      view_info(occupied_storage)
      |> with_background(ui.White)
  }
}

/// Encloses the view into a rectangle the size of the screen and the given
/// background colour.
fn with_background(element: ui.Element, colour: ui.Colour) -> ui.Element {
  ui.stack([element])
  |> ui.width(ui.FixedSize(250))
  |> ui.height(ui.FixedSize(122))
  |> ui.background(colour)
}

fn view_menu(
  menu: Menu(LauncherItem),
  battery_percentage: Int,
  show_description: Bool,
) -> ui.Element {
  let menu_view =
    ui.stack({
      use is_selected, item <- menu.map(menu)
      let pointer = case is_selected {
        True -> ui.text(">")
        False -> ui.text(" ")
      }
      ui.stack([pointer, ui.text(app_name_to_string(item))])
      |> ui.direction(ui.Inline)
      |> ui.gap(8)
    })

  let battery =
    percentage_bar(1.0 -. int.to_float(battery_percentage) /. 100.0, ui.White)
    |> ui.width(ui.FixedSize(16))
    |> ui.height(ui.FixedSize(8))

  let description = case show_description {
    True -> view_description(menu.selected_item(menu))
    False -> ui.stack([]) |> ui.height(ui.Grow) |> ui.width(ui.Grow)
  }

  let right_column =
    ui.stack([
      ui.stack([
        ui.stack([]) |> ui.width(ui.Grow),
        battery,
      ])
        |> ui.direction(ui.Inline)
        |> ui.width(ui.Grow),
      ui.stack([]) |> ui.height(ui.Grow),
      description,
    ])
    |> ui.height(ui.Grow)

  ui.stack([
    menu_view,
    ui.stack([]) |> ui.width(ui.Grow),
    right_column,
  ])
  |> ui.direction(ui.Inline)
  |> ui.height(ui.Grow)
  |> ui.width(ui.Grow)
  |> ui.padding(px: 16)
}

fn view_description(item: Result(LauncherItem, Nil)) -> ui.Element {
  case item {
    Error(_) -> ui.stack([])
    Ok(item) -> {
      let spacer = ui.stack([]) |> ui.width(ui.Grow)
      let right_align = fn(text) {
        ui.stack([spacer, ui.text(text) |> ui.colour(ui.White)])
        |> ui.width(ui.Grow)
        |> ui.direction(ui.Inline)
      }

      case item {
        RollD20 ->
          ui.stack([
            right_align("roll a die"),
            right_align("with 20 faces"),
          ])
          |> ui.padding(8)
          |> ui.background(ui.Black)
        GoToSleep ->
          ui.stack([
            right_align("put the device"),
            right_align("to sleep"),
          ])
          |> ui.padding(8)
          |> ui.background(ui.Black)
        Info -> ui.stack([])
      }
    }
  }
}

fn app_name_to_string(item: LauncherItem) -> String {
  case item {
    RollD20 -> "D20"
    Info -> "info"
    GoToSleep -> "sleep"
  }
}

fn view_sleep() -> ui.Element {
  ui.stack([
    ui.text("  .                       .    ") |> ui.colour(ui.White),
    ui.text("             +                 ") |> ui.colour(ui.White),
    ui.text("       (                       ") |> ui.colour(ui.White),
    ui.text("                 *          .  ") |> ui.colour(ui.White),
    ui.text("   *                    zz     ") |> ui.colour(ui.White),
    ui.text("                .           zz ") |> ui.colour(ui.White),
    ui.text("     .                    zz   ") |> ui.colour(ui.White),
  ])
}

fn view_roller(
  menu: Menu(LauncherItem),
  battery_percentage: Int,
  outcome: Option(Int),
) -> ui.Element {
  let menu = view_menu(menu, battery_percentage, False)
  let text = case outcome {
    None -> "rolling..."
    Some(outcome) -> int.to_string(outcome)
  }

  ui.stack([
    ui.stack([ui.text(text) |> ui.colour(ui.White)])
      |> ui.padding(16)
      |> ui.background(ui.Black)
      |> centered,
    menu,
  ])
  |> ui.direction(ui.Depth)
}

fn view_info(occupied_storage: Option(Result(Int, Nil))) -> ui.Element {
  let info_line = fn(title, content) {
    ui.stack([ui.text(title), content])
    |> ui.gap(px: 16)
    |> ui.direction(ui.Inline)
    |> ui.width(ui.Grow)
  }

  ui.stack([
    ui.text("System info"),
    ui.stack([
      info_line("Version", ui.text("0.1.0")),
      info_line("Storage", case occupied_storage {
        None -> ui.text("loading...")
        Some(Error(_)) -> ui.text("error!")
        Some(Ok(space)) -> view_usage_bar(space)
      }),
    ])
      |> ui.width(ui.Grow),
  ])
  |> ui.width(ui.Grow)
  |> ui.gap(px: 8)
  |> ui.padding(px: 16)
}

fn view_usage_bar(space: Int) -> ui.Element {
  let percentage_usage = int.to_float(space) /. int.to_float(4 * 1024 * 1024)
  let percentage_bar =
    percentage_bar(percentage_usage, ui.Black)
    |> ui.width(ui.Grow)
    |> ui.height(ui.FixedSize(16))

  let text_description =
    ui.stack([
      ui.stack([]) |> ui.width(ui.Grow),
      ui.text(pretty_bytes(space) <> "/4MB used"),
    ])
    |> ui.direction(ui.Inline)
    |> ui.width(ui.Grow)

  ui.stack([percentage_bar, text_description])
  |> ui.width(ui.Grow)
}

fn pretty_bytes(space: Int) -> String {
  case space {
    _ if space < 1024 -> int.to_string(space) <> "B"
    _ if space < 1024 * 1024 -> int.to_string(space / 1024) <> "KB"
    // TODO)) should have a decimal place
    _ -> int.to_string(space / 1024 / 1024) <> "MB"
  }
}

// TODO)) workaround lack of alignment primitives, would be nicer if particle
// actually had that
fn centered(element) {
  let vertical_spacer = ui.stack([]) |> ui.height(ui.Grow)
  let horizontal_spacer = ui.stack([]) |> ui.width(ui.Grow)

  ui.stack([
    vertical_spacer,
    ui.stack([horizontal_spacer, element, horizontal_spacer])
      |> ui.width(ui.Grow)
      |> ui.direction(ui.Inline),
    vertical_spacer,
  ])
  |> ui.width(ui.Grow)
  |> ui.height(ui.Grow)
}

fn percentage_bar(percentage_usage: Float, bar_color: ui.Colour) -> ui.Element {
  let #(bar_color, bg_color) = case bar_color {
    ui.White | ui.Transparent -> #(ui.White, ui.Black)
    ui.Black -> #(ui.Black, ui.White)
  }

  let percentage_bar =
    ui.stack([
      ui.stack([])
        |> ui.width(ui.Limit(ui.PercentLimit(percentage_usage)))
        |> ui.height(ui.Grow)
        |> ui.background(bar_color),
      ui.stack([])
        |> ui.width(ui.Grow)
        |> ui.height(ui.Grow)
        |> ui.background(bg_color),
    ])
    |> ui.direction(ui.Depth)
    |> ui.height(ui.Grow)
    |> ui.width(ui.Grow)

  let percentage_bar_with_horizontal_border =
    ui.stack([
      ui.stack([])
        |> ui.width(ui.FixedSize(1))
        |> ui.height(ui.Grow)
        |> ui.background(ui.Black),
      percentage_bar,
      ui.stack([])
        |> ui.width(ui.FixedSize(1))
        |> ui.height(ui.Grow)
        |> ui.background(ui.Black),
    ])
    |> ui.direction(ui.Inline)
    |> ui.width(ui.Grow)
    |> ui.height(ui.Grow)

  ui.stack([
    ui.stack([])
      |> ui.height(ui.FixedSize(1))
      |> ui.width(ui.Grow)
      |> ui.background(ui.Black),
    percentage_bar_with_horizontal_border,
    ui.stack([])
      |> ui.height(ui.FixedSize(1))
      |> ui.width(ui.Grow)
      |> ui.background(ui.Black),
  ])
  |> ui.direction(ui.Block)
}
