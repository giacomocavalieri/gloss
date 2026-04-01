import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gloss/button.{Click, DoubleClick, LongPress, SuperLongPress}
import gloss/esp
import gloss/menu.{type Menu}
import gloss/posix.{type Directory}
import gloss/screen.{type Screen}
import gloss/ui
import string_width

const pin_button = 0

// TODO))
// - [ ] refactor basic ui building blocks
// - [ ] go to sleep after some inactive time
// - [ ] double click (?)
//
pub fn start() -> Nil {
  io.println("Booting gloss")
  let assert Ok(file_system) = esp.mount("/dev/partition/by-name/fs", "/user")

  let screen =
    screen.init(screen.Configuration(
      miso_pin: -1,
      mosi_pin: 2,
      clock_pin: 3,
      chip_select_pin: 4,
      data_command_pin: 5,
      reset_pin: 6,
      busy_pin: 7,
      power_pin: 45,
      clock_speed_hz: 6_000_000,
    ))
  let assert Ok(_) = screen.turn_on(screen)
  let assert Ok(_) = screen.enable_fast_mode(screen)

  let launcher = process.new_name("launcher")
  process.spawn(fn() {
    let assert Ok(_) = process.register(process.self(), launcher)
    let self = process.named_subject(launcher)
    let screen_state = ScreenState(0)
    let model = init()
    let assert Ok(_) = render(screen, Full, view(model))
    application_loop(self, screen, screen_state, model, update, view)
  })

  // We start a process to listen for button presses, this will be sending
  // messages to the launcher process.
  process.spawn(fn() {
    use click <- button.watch(pin_button)
    process.send(process.named_subject(launcher), UserClickedButton(click))
  })

  process.sleep_forever()

  //TODO
  let assert Ok(_) = esp.unmount(file_system)
  Nil
}

type ScreenState {
  ScreenState(consecutive_fast_refreshes: Int)
}

type Message(message) {
  GotMessage(message)
  UserClickedButton(button.Event)
}

type Refresh {
  Fast
  Full
  Skip
}

type Effect(message) {
  Effect(run: fn(fn(message) -> Nil) -> Nil)
}

fn effect_none() -> Effect(a) {
  Effect(fn(_dispatch) { Nil })
}

fn effect_from(fun: fn(fn(message) -> Nil) -> a) -> Effect(message) {
  Effect(fn(dispatch) {
    fun(dispatch)
    Nil
  })
}

fn application_loop(
  self: Subject(Message(message)),
  screen: Screen,
  screen_state: ScreenState,
  model: model,
  update: fn(model, Message(message)) -> #(model, Refresh, Effect(message)),
  view: fn(model) -> List(ui.Component),
) -> Nil {
  let event = process.receive_forever(self)
  let #(new_model, refresh, effect) = update(model, event)
  let #(screen_state, refresh) = update_screen_state(screen_state, refresh)
  let assert Ok(_) = render(screen, refresh, view(new_model))
  effect.run(fn(message) { process.send(self, GotMessage(message)) })
  application_loop(self, screen, screen_state, new_model, update, view)
}

fn update_screen_state(
  screen_state: ScreenState,
  refresh: Refresh,
) -> #(ScreenState, Refresh) {
  let ScreenState(consecutive_fast_refreshes:) = screen_state
  let refresh = case refresh, consecutive_fast_refreshes >= 5 {
    Skip, _ -> Skip
    _, True -> Full
    _, False -> refresh
  }
  let state = case refresh {
    Skip -> screen_state
    Full -> ScreenState(consecutive_fast_refreshes: 0)
    Fast -> {
      let consecutive_fast_refreshes = consecutive_fast_refreshes + 1
      ScreenState(consecutive_fast_refreshes:)
    }
  }
  #(state, refresh)
}

fn render(
  screen: screen.Screen,
  refresh: Refresh,
  ui: List(ui.Component),
) -> Result(Nil, Nil) {
  case refresh {
    Skip -> Ok(Nil)
    Fast -> {
      use _ <- result.try(screen.turn_on(screen))
      use _ <- result.try(screen.update(screen, ui))
      use _ <- result.try(screen.turn_off(screen))
      Ok(Nil)
    }
    Full -> {
      use _ <- result.try(screen.turn_on(screen))
      use _ <- result.try(screen.disable_fast_mode(screen))
      use _ <- result.try(screen.update(screen, ui))
      use _ <- result.try(screen.enable_fast_mode(screen))
      use _ <- result.try(screen.turn_off(screen))
      Ok(Nil)
    }
  }
}

@external(erlang, "atomvm", "random")
fn random() -> Int

type LauncherItem {
  RollD20
  Bookshelf
  GoToSleep
  Info
}

type Model {
  Model(menu: Menu(LauncherItem), active_application: Option(Application))
}

type Application {
  D20Roller(outcome: Option(Int))
  Sleeping
  Reader(books: Menu(BookPreview))
  InfoApp(occupied_storage: Option(Result(Int, Nil)))
}

type BookPreview {
  BookPreview(title: String, read: Int)
}

type ApplicationMessage {
  D20Rolled(outcome: Int)
  ComputedOccupiedStorage(bytes: Result(Int, Nil))
}

fn init() -> Model {
  Model(
    menu: menu.from_list([RollD20, Bookshelf, Info, GoToSleep]),
    active_application: None,
  )
}

fn update(
  model: Model,
  message: Message(ApplicationMessage),
) -> #(Model, Refresh, Effect(ApplicationMessage)) {
  case model.active_application, message {
    // A super long press puts the device to sleep, no matter what.
    _, UserClickedButton(SuperLongPress) -> {
      let model = Model(..model, active_application: Some(Sleeping))
      #(model, Full, go_to_sleep())
    }

    // ---- MAIN LAUNCHER ------------------------------------------------------
    None, UserClickedButton(Click) -> {
      let menu = menu.next(model.menu)
      let model = Model(..model, menu:)
      #(model, Fast, effect_none())
    }
    None, UserClickedButton(DoubleClick) -> {
      #(model, Skip, effect_none())
    }
    None, UserClickedButton(LongPress) ->
      case menu.selected_item(model.menu) {
        Error(_) -> #(model, Fast, effect_none())
        Ok(RollD20) -> {
          let model = Model(..model, active_application: Some(D20Roller(None)))
          #(model, Skip, roll_d_20())
        }
        Ok(Bookshelf) -> {
          let books =
            menu.from_list([
              BookPreview("Dracula", 12),
              BookPreview("Frankenstein", 50),
              BookPreview("Carmilla", 100),
            ])
          let model = Model(..model, active_application: Some(Reader(books:)))
          #(model, Full, effect_none())
        }
        Ok(Info) -> {
          let model = Model(..model, active_application: Some(InfoApp(None)))
          #(model, Skip, get_occupied_storage_bytes())
        }
        Ok(GoToSleep) -> {
          let model = Model(..model, active_application: Some(Sleeping))
          #(model, Full, go_to_sleep())
        }
      }

    // ---- D20 APP ------------------------------------------------------------
    // Inside the D20 app, a single click rerolls the dice, while a long press
    // brings me back to the menu.
    Some(D20Roller(_)), UserClickedButton(LongPress) -> {
      #(model, Skip, effect_none())
    }
    Some(D20Roller(_)), UserClickedButton(DoubleClick) -> {
      let model = Model(..model, active_application: None)
      #(model, Fast, effect_none())
    }
    Some(D20Roller(_)), UserClickedButton(Click) -> {
      #(model, Skip, roll_d_20())
    }
    Some(D20Roller(old_outcome)), GotMessage(D20Rolled(outcome)) -> {
      let active_application = Some(D20Roller(Some(outcome)))
      let model = Model(..model, active_application:)
      let refresh = case old_outcome == Some(outcome) {
        True -> Full
        False -> Fast
      }
      #(model, refresh, effect_none())
    }
    Some(_), GotMessage(D20Rolled(_)) -> #(model, Skip, effect_none())
    None, GotMessage(D20Rolled(_)) -> #(model, Skip, effect_none())

    // ---- READER APP ---------------------------------------------------------
    Some(Reader(books:)), UserClickedButton(Click) -> {
      let reader = Reader(books: menu.next(books))
      let model = Model(..model, active_application: Some(reader))
      #(model, Fast, effect_none())
    }
    Some(Reader(_)), UserClickedButton(LongPress) -> {
      #(model, Skip, effect_none())
    }
    Some(Reader(_)), UserClickedButton(DoubleClick) -> {
      let model = Model(..model, active_application: None)
      #(model, Full, effect_none())
    }

    // ---- INFO APP -----------------------------------------------------------
    Some(InfoApp(_)), UserClickedButton(Click)
    | Some(InfoApp(_)), UserClickedButton(LongPress)
    -> #(model, Skip, effect_none())
    Some(InfoApp(_)), UserClickedButton(DoubleClick) -> {
      let model = Model(..model, active_application: None)
      #(model, Fast, effect_none())
    }
    Some(InfoApp(None)), GotMessage(ComputedOccupiedStorage(bytes:)) -> {
      let info_app = InfoApp(Some(bytes))
      let model = Model(..model, active_application: Some(info_app))
      #(model, Fast, effect_none())
    }
    _, GotMessage(ComputedOccupiedStorage(_)) -> #(model, Skip, effect_none())

    // ---- SLEEPING APP -------------------------------------------------------
    // When we are sleeping the device is actually always turned off, so we
    // can't really receive any messages.
    Some(Sleeping), UserClickedButton(Click)
    | Some(Sleeping), UserClickedButton(LongPress)
    | Some(Sleeping), UserClickedButton(DoubleClick)
    -> #(model, Skip, effect_none())
  }
}

fn go_to_sleep() -> Effect(ApplicationMessage) {
  use _dispatch <- effect_from
  let assert Ok(_) = esp.deep_sleep_gpio_wakeup(0, 0)
  esp.deep_sleep()
}

fn roll_d_20() -> Effect(ApplicationMessage) {
  use dispatch <- effect_from
  let message = D20Rolled(int.absolute_value(random()) % 20 + 1)
  dispatch(message)
}

fn get_occupied_storage_bytes() -> Effect(ApplicationMessage) {
  use dispatch <- effect_from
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

fn view(model: Model) -> List(ui.Component) {
  let Model(menu:, active_application:) = model

  case active_application {
    None -> view_menu(menu)
    Some(D20Roller(outcome:)) -> {
      let outcome = int.to_string(outcome |> option.unwrap(1))
      let content_width = string.byte_size(outcome) * 8
      let content_height = 16
      let padding = 16

      let center_x = 250 / 2
      let center_y = 122 / 2

      let text_x = center_x - content_width / 2
      let text_y = center_y - content_height / 2

      let box_x = text_x - padding
      let box_y = text_y - padding
      let width = padding * 2 + content_width
      let height = padding * 2 + content_height

      [
        ui.text(text_x, text_y, outcome)
          |> ui.colour(ui.white)
          |> ui.background_colour(ui.black),
        ui.rectangle(x: box_x, y: box_y, width:, height:, colour: ui.black),
        ..view_menu(menu)
      ]
    }

    Some(Reader(books:)) -> view_books_menu(books)
    Some(InfoApp(occupied_storage:)) -> view_info(occupied_storage)

    Some(Sleeping) -> [
      white_on_black(ui.text(0, 00, "  .                       .    ")),
      white_on_black(ui.text(0, 16, "             +                 ")),
      white_on_black(ui.text(0, 32, "       (                       ")),
      white_on_black(ui.text(0, 48, "                 *          .  ")),
      white_on_black(ui.text(0, 64, "   *                    zz     ")),
      white_on_black(ui.text(0, 80, "                .           zz ")),
      white_on_black(ui.text(0, 96, "     .                    zz   ")),
      black_background(),
    ]
  }
}

fn view_books_menu(books: Menu(BookPreview)) -> List(ui.Component) {
  let max_width =
    menu.fold(books, 0, fn(acc, _, book) {
      int.max(acc, string_width.dimensions(book.title).columns)
    })

  let #(_, items) =
    menu.fold(books, #(16, []), fn(acc, selected, book) {
      let BookPreview(title:, read:) = book
      let #(offset, items) = acc
      let prefix = case selected {
        True -> "> "
        False -> "  "
      }

      let max_chars = max_width
      let bar_start = { { max_chars + 2 } * 8 } + 32
      let bar_end = 250 - 16
      let bar_width =
        { int.to_float(bar_end - bar_start) *. { int.to_float(read) /. 100.0 } }
        |> float.round
      let bar = ui.rectangle(bar_start, offset + 3, bar_width, 10, ui.white)
      let title =
        string_width.align(
          title,
          to: max_chars,
          align: string_width.Left,
          with: " ",
        )
      let item = white_on_black(ui.text(16, offset, prefix <> title))
      #(offset + 16, [bar, item, ..items])
    })

  list.reverse([black_background(), ..items])
}

fn view_menu(menu: Menu(LauncherItem)) -> List(ui.Component) {
  let #(_, items) =
    menu.fold(menu, #(16, []), fn(acc, selected, item) {
      let #(offset, items) = acc
      let prefix = case selected {
        True -> "> "
        False -> "  "
      }
      let item = launcher_item_to_string(item)
      let item = ui.text(16, offset, prefix <> item)
      #(offset + 16, [item, ..items])
    })

  list.reverse([white_background(), ..items])
}

/// 4 MBs, the size of the device's file system's partition.
const storage = 4_194_304

fn view_info(occupied_storage: Option(Result(Int, Nil))) -> List(ui.Component) {
  let title = ui.text(16, 16, "System info")

  let bar_start = 80
  let bar_end = 250 - 16
  let total_width = bar_end - bar_start
  let used_percent = case occupied_storage {
    None | Some(Error(_)) -> 0.0
    Some(Ok(bytes)) -> int.to_float(bytes) /. int.to_float(storage)
  }
  let filled_width = float.round(used_percent *. int.to_float(total_width))

  let pretty_percent =
    float.round(used_percent *. 100.0)
    |> int.to_string
    |> string.append("%")

  [
    title,
    ui.text(16, 48, "Storag\ne "),
    ui.text(bar_start, 48, pretty_percent) |> white_on_black,
    ui.rectangle(bar_start, 48, filled_width, 16, ui.black),
    ui.rectangle(bar_start, 48, total_width, 16, ui.white),
    ui.rectangle(bar_start - 1, 48 - 1, total_width + 2, 16 + 2, ui.black),
    white_background(),
  ]
}

fn readable_bytes(bytes: Int) -> String {
  case Nil {
    _ if bytes < 1024 -> int.to_string(bytes) <> "B"
    _ if bytes < 1024 * 1024 -> int.to_string(bytes / 1024) <> "KB"
    _ -> int.to_string(bytes / 1024 / 1024) <> "MB"
  }
}

fn white_background() {
  ui.rectangle(x: 0, y: 0, width: 250, height: 122, colour: ui.white)
}

fn black_background() {
  ui.rectangle(x: 0, y: 0, width: 250, height: 122, colour: ui.black)
}

fn white_on_black(component) {
  component
  |> ui.colour(ui.white)
  |> ui.background_colour(ui.black)
}

fn launcher_item_to_string(item: LauncherItem) -> String {
  case item {
    RollD20 -> "roll a D20"
    Bookshelf -> "bookshelf"
    Info -> "info"
    GoToSleep -> "go to sleep"
  }
}
