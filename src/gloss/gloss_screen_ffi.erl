-module(gloss_screen_ffi).

-export([do_init/6, enable_fast_mode/1, disable_fast_mode/1, update/2]).

do_init(Spi, Compatible, Cs, Dc, Reset, Busy) ->
    open_port({spawn, "display"}, [
        {spi_host, Spi},
        {compatible, Compatible},
        {cs, Cs},
        {dc, Dc},
        {reset, Reset},
        {busy, Busy}
    ]).

enable_fast_mode({screen, Screen, _}) ->
    case port:call(Screen, {fastmode, on}) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.

disable_fast_mode({screen, Screen, _}) ->
    case port:call(Screen, {fastmode, off}) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.

update({screen, Screen, _}, Elements) ->
    case port:call(Screen, {update, Elements}) of
        ok -> {ok, nil};
        _ -> {error, nil}
    end.
