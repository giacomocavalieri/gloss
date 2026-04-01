import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/otp/actor
import gleam/otp/supervision
import gloss/pin

const five_minutes = 300_000

pub fn supervised(
  on_measurement: fn(Int) -> a,
) -> supervision.ChildSpecification(Nil) {
  use <- supervision.worker

  actor.new_with_initialiser(500, fn(self) {
    process.send(self, Nil)
    Ok(actor.initialised(self))
  })
  |> actor.on_message(fn(self, _message) {
    let percentage = read_battery_percentage()
    let _ = on_measurement(percentage)
    process.send_after(self, five_minutes, Nil)
    actor.continue(self)
  })
  |> actor.start
}

fn read_battery_percentage() -> Int {
  let assert Ok(_) = pin.mode(20, pin.Input)
  let assert Ok(_) = pin.mode(19, pin.Output)
  let assert Ok(_) = pin.set(19, to: pin.Low)
  process.sleep(12)
  let assert Ok(milli) = pin.read_analog(20)
  let milli = milli * 2
  let assert Ok(_) = pin.set(19, to: pin.High)

  let compute = fn(voltage_high, voltage_low, percentage_high, percentage_low) {
    let t =
      int.to_float(milli - voltage_low)
      /. int.to_float(voltage_high - voltage_low)

    float.ceiling(t *. int.to_float(percentage_high - percentage_low))
    |> float.round
    |> int.add(percentage_low)
    |> int.clamp(0, 100)
  }

  case Nil {
    _ if milli >= 4200 -> compute(4200, 4150, 100, 95)
    _ if milli >= 4150 -> compute(4150, 4110, 95, 90)
    _ if milli >= 4110 -> compute(4110, 4080, 90, 85)
    _ if milli >= 4080 -> compute(4080, 4050, 85, 80)
    _ if milli >= 4050 -> compute(4050, 4020, 80, 75)
    _ if milli >= 4020 -> compute(4020, 3990, 75, 70)
    _ if milli >= 3990 -> compute(3990, 3960, 70, 62)
    _ if milli >= 3960 -> compute(3960, 3930, 62, 55)
    _ if milli >= 3930 -> compute(3930, 3900, 55, 48)
    _ if milli >= 3900 -> compute(3900, 3870, 48, 40)
    _ if milli >= 3870 -> compute(3870, 3840, 40, 32)
    _ if milli >= 3840 -> compute(3840, 3810, 32, 24)
    _ if milli >= 3810 -> compute(3810, 3780, 24, 18)
    _ if milli >= 3780 -> compute(3780, 3750, 18, 13)
    _ if milli >= 3750 -> compute(3750, 3720, 13, 9)
    _ if milli >= 3720 -> compute(3720, 3690, 9, 6)
    _ if milli >= 3690 -> compute(3690, 3650, 6, 4)
    _ if milli >= 3650 -> compute(3650, 3550, 4, 2)
    _ if milli >= 3550 -> compute(3550, 3400, 2, 0)
    _ -> 0
  }
}
