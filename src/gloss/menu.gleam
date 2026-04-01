import gleam/list

/// A menu where one of the items is always selected.
///
pub opaque type Menu(a) {
  Menu(prev: List(a), next: List(a))
}

pub fn from_list(items: List(a)) -> Menu(a) {
  Menu(prev: [], next: items)
}

/// Returns the currently selected item, if any.
///
pub fn selected_item(menu: Menu(a)) -> Result(a, Nil) {
  case menu.next {
    [] -> Error(Nil)
    [active, ..] -> Ok(active)
  }
}

/// Advances the focus to the next element in the menu, looping back to the
/// first one if we're on the last one.
///
pub fn next(menu: Menu(a)) -> Menu(a) {
  case menu {
    Menu(prev:, next: []) -> Menu(prev: [], next: list.reverse(prev))
    Menu(prev:, next: [first]) ->
      Menu(prev: [], next: list.reverse([first, ..prev]))
    Menu(prev:, next: [first, ..next]) -> Menu(prev: [first, ..prev], next:)
  }
}

/// Moves the focus to the previous element in the menu, looping back to the
/// first one if we're on the last one.
///
pub fn prev(menu: Menu(a)) -> Menu(a) {
  case menu {
    Menu(prev: [first, ..prev], next:) -> Menu(prev:, next: [first, ..next])
    Menu(prev: [], next:) ->
      case list.reverse(next) {
        [] -> Menu(prev: [], next: [])
        [first, ..prev] -> Menu(prev:, next: [first])
      }
  }
}

/// Goes over all the menu elements in order, the callback also takes a boolean
/// that is true if the current element is selected in the menu.
pub fn fold(menu: Menu(a), acc: acc, fun: fn(acc, Bool, a) -> acc) -> acc {
  let acc =
    list.fold(list.reverse(menu.prev), acc, fn(acc, item) {
      fun(acc, False, item)
    })

  case menu.next {
    [] -> acc
    [first, ..rest] ->
      list.fold(rest, fun(acc, True, first), fn(acc, item) {
        fun(acc, False, item)
      })
  }
}

pub fn map(menu: Menu(a), fun: fn(Bool, a) -> b) -> List(b) {
  fold(menu, [], fn(acc, selected, item) { [fun(selected, item), ..acc] })
  |> list.reverse
}
