import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom
import gleam/erlang/process.{type Selector}

pub type Value {
  High
  Low
}

pub type Mode {
  Output
  Input
}

pub type Trigger {
  Rising
  Falling
  RisingAndFalling
}

pub type Interrupt {
  Interrupt(pin: Int)
}

@external(erlang, "gloss_pin_ffi", "set")
pub fn set(pin: Int, to value: Value) -> Result(Nil, Nil)

@external(erlang, "gloss_pin_ffi", "mode")
pub fn mode(pin: Int, mode: Mode) -> Result(Nil, Nil)

@external(erlang, "gloss_pin_ffi", "listen")
pub fn listen(pin: Int, for trigger: Trigger) -> Result(Nil, Nil)

pub fn interrupt_selector() -> Selector(Interrupt) {
  process.select_record(
    process.new_selector(),
    tag: atom.create("gpio_interrupt"),
    fields: 1,
    mapping: decode_gpio_interrupt_message,
  )
}

@external(erlang, "gloss_pin_ffi", "decode_gpio_interrupt_message")
fn decode_gpio_interrupt_message(dynamic: Dynamic) -> Interrupt

@external(erlang, "gloss_pin_ffi", "read_analog")
pub fn read_analog(pin: Int) -> Result(Int, Nil)
