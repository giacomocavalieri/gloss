import gleam/erlang/atom.{type Atom}

//
// // A stack is vertical by default.
// // A stack has some gap between items by default.
// // Items can be text or boxes.
//
// ui.stack([], [
//   ui.text("wibble wobble"),
//   ui.text("wibble woo"),
// ])
//
//

pub type Component {
  Text(
    x: Int,
    y: Int,
    font: Atom,
    colour: Int,
    background_colour: Int,
    text: String,
  )
  Rect(x: Int, y: Int, width: Int, height: Int, colour: Int)
  Image(
    x: Int,
    y: Int,
    background_colour: Int,
    data: #(Atom, Int, Int, BitArray),
  )
}

pub const black = 0xFFFFFF

pub const white = 0x000000

pub fn text(x: Int, y: Int, content: String) -> Component {
  Text(
    x:,
    y:,
    font: atom.create("default16px"),
    colour: black,
    background_colour: white,
    text: content,
  )
}

pub fn image(
  x x: Int,
  y y: Int,
  width width: Int,
  height height: Int,
  pixels pixels: BitArray,
) {
  Image(x:, y:, background_colour: white, data: #(
    atom.create("rgba8888"),
    width,
    height,
    pixels,
  ))
}

pub fn colour(component: Component, colour: Int) -> Component {
  case component {
    Text(..) -> Text(..component, colour:)
    Rect(..) -> Rect(..component, colour:)
    Image(..) -> component
  }
}

pub fn background_colour(
  component: Component,
  background_colour: Int,
) -> Component {
  case component {
    Text(..) -> Text(..component, background_colour:)
    Image(..) -> Image(..component, background_colour:)
    Rect(..) -> component
  }
}

pub fn rectangle(
  x x: Int,
  y y: Int,
  width width: Int,
  height height: Int,
  colour colour: Int,
) -> Component {
  Rect(x:, y:, width:, height:, colour:)
}
