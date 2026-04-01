import gleam/erlang/atom.{type Atom}
import gleam/erlang/port.{type Port}
import gleam/list

pub type Bus {
  Bus(sclk: Int, mosi: Int, miso: Int)
}

pub type Device {
  Device(
    name: Atom,
    clock_speed_hz: Int,
    mode: Mode,
    chip_select_pin: Int,
    address_bits: Int,
    command_bits: Int,
  )
}

pub type Mode {
  Zero
  One
  Two
  Three
}

pub fn open(bus: Bus, devices: List(Device)) {
  let bus_config = [
    #(atom.create("sclk"), bus.sclk),
    #(atom.create("mosi"), bus.mosi),
    #(atom.create("miso"), bus.miso),
  ]

  let device_configs = {
    use device <- list.map(devices)
    #(device.name, [
      #(atom.create("clock_speed_hz"), device.clock_speed_hz),
      #(atom.create("cs"), device.chip_select_pin),
      #(atom.create("address_len_bits"), device.address_bits),
      #(atom.create("command_len_bits"), device.command_bits),
      #(atom.create("mode"), case device.mode {
        Zero -> 0
        One -> 1
        Two -> 2
        Three -> 3
      }),
    ])
  }

  do_open(bus_config, device_configs)
}

@external(erlang, "gloss_spi_ffi", "do_open")
fn do_open(
  bus_config: List(#(Atom, Int)),
  device_configs: List(#(Atom, List(#(Atom, Int)))),
) -> Port
