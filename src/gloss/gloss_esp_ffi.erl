-module(gloss_esp_ffi).

-export([deep_sleep_gpio_wakeup/2, mount/2, unmount/1]).

deep_sleep_gpio_wakeup(Pin, Mode) ->
    case esp:sleep_enable_ext0_wakeup(Pin, Mode) of
        ok -> {ok, nil};
        error -> {error, nil}
    end.

mount(Source, Target) ->
    case esp:mount(Source, Target, fat, []) of
        {ok, FileSystem} -> {ok, FileSystem};
        {error, _} -> {error, nil}
    end.

unmount(FileSystem) ->
    case esp:umount(FileSystem) of
        ok -> {ok, nil};
        {error, _} -> {error, nil}
    end.
