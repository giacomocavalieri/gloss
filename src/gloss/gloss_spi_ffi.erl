-module(gloss_spi_ffi).

-export([do_open/2]).

do_open(BusConfig, DeviceConfig) ->
    spi:open([
        {bus_config, BusConfig},
        {device_config, DeviceConfig}
    ]).
