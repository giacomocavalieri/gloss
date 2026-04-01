import gleam/erlang/atom
import gleam/erlang/port.{type Port}
import gleam/erlang/process
import gleam/result
import gloss/pin
import gloss/spi
import gloss/ui.{type Component}

/// The Heltec 1.2 wireless paper eink display.
pub opaque type Screen {
  Screen(port: Port, configuration: Configuration)
}

pub type Configuration {
  Configuration(
    clock_pin: Int,
    chip_select_pin: Int,
    data_command_pin: Int,
    reset_pin: Int,
    busy_pin: Int,
    mosi_pin: Int,
    miso_pin: Int,
    power_pin: Int,
    clock_speed_hz: Int,
  )
}

pub fn init(configuration: Configuration) -> Screen {
  let bus =
    spi.Bus(
      sclk: configuration.clock_pin,
      mosi: configuration.mosi_pin,
      miso: configuration.miso_pin,
    )

  let spi =
    spi.open(bus, [
      spi.Device(
        name: atom.create("eink"),
        clock_speed_hz: configuration.clock_speed_hz,
        mode: spi.Zero,
        chip_select_pin: configuration.chip_select_pin,
        address_bits: 8,
        command_bits: 8,
      ),
    ])

  let port =
    do_init(
      spi,
      "heltec,e0213a367",
      configuration.chip_select_pin,
      configuration.data_command_pin,
      configuration.reset_pin,
      configuration.busy_pin,
    )

  Screen(port, configuration:)
}

@external(erlang, "gloss_screen_ffi", "do_init")
fn do_init(
  spi: Port,
  compatible: String,
  chip_select_pin: Int,
  data_command_pin: Int,
  reset_pin: Int,
  busy_pin: Int,
) -> Port

pub fn turn_on(screen: Screen) -> Result(Nil, Nil) {
  let power_pin = screen.configuration.power_pin
  use _ <- result.try(pin.mode(power_pin, pin.Output))
  use _ <- result.try(pin.set(power_pin, to: pin.Low))
  process.sleep(100)
  Ok(Nil)
}

pub fn turn_off(screen: Screen) -> Result(Nil, Nil) {
  let power_pin = screen.configuration.power_pin
  use _ <- result.try(pin.mode(power_pin, pin.Output))
  use _ <- result.try(pin.set(power_pin, to: pin.High))
  Ok(Nil)
}

@external(erlang, "gloss_screen_ffi", "enable_fast_mode")
pub fn enable_fast_mode(screen: Screen) -> Result(Nil, Nil)

@external(erlang, "gloss_screen_ffi", "disable_fast_mode")
pub fn disable_fast_mode(screen: Screen) -> Result(Nil, Nil)

@external(erlang, "gloss_screen_ffi", "update")
pub fn update(screen: Screen, components: List(Component)) -> Result(Nil, Nil)
