@external(erlang, "gloss_esp_ffi", "deep_sleep_gpio_wakeup")
pub fn deep_sleep_gpio_wakeup(pin: Int, mode: Int) -> Result(Nil, Nil)

@external(erlang, "esp", "deep_sleep")
pub fn deep_sleep() -> a

pub type FileSystem

@external(erlang, "gloss_esp_ffi", "mount")
pub fn mount(source: String, path: String) -> Result(FileSystem, Nil)

@external(erlang, "gloss_esp_ffi", "unmount")
pub fn unmount(file_system: FileSystem) -> Result(Nil, Nil)
