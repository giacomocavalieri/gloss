-module(gloss_pin_ffi).

-export([decode_gpio_interrupt_message/1, set/2, mode/2, listen/2, read_analog/1]).

set(Pin, Value) ->
    case gpio:digital_write(Pin, Value) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.

mode(Pin, Mode) ->
    case gpio:set_pin_mode(Pin, Mode) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.

listen(Pin, Trigger) ->
    AvmTrigger = case Trigger of
        rising -> rising;
        falling -> falling;
        rising_and_falling -> both
    end,
    case gpio:attach_interrupt(Pin, AvmTrigger) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.

decode_gpio_interrupt_message({_, Pin}) when is_integer(Pin) ->
    {interrupt, Pin}.

read_analog(Pin) ->
    case esp_adc:start(Pin, [{bitwidth, bit_max}, {atten, db_12}]) of
        ok ->
            Result =
                case esp_adc:read(Pin) of
                    {ok, {_, MilliVolts}} -> {ok, MilliVolts};
                    {error, _} -> {error, nil}
                end,
            esp_adc:stop(Pin),
            Result;
        _ -> {error, nil}
    end.
