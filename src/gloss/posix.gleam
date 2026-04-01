pub type File

pub type Directory

pub type Mode {
  Read
  Write
  Append
}

@external(erlang, "gloss_posix_ffi", "open_directory")
pub fn open_directory(path: String) -> Result(Directory, Nil)

@external(erlang, "gloss_posix_ffi", "close_directory")
pub fn close_directory(directory: Directory) -> Result(Nil, Nil)

@external(erlang, "gloss_posix_ffi", "read_directory")
pub fn read_directory(directory: Directory) -> Result(String, Nil)

@external(erlang, "gloss_posix_ffi", "open")
pub fn open(path: String, mode: Mode) -> Result(File, Nil)

@external(erlang, "gloss_posix_ffi", "close")
pub fn close(file: File) -> Result(Nil, Nil)

@external(erlang, "gloss_posix_ffi", "write")
pub fn write(file: File, content: String) -> Result(Nil, Nil)

@external(erlang, "gloss_posix_ffi", "is_directory")
pub fn is_directory(path: String) -> Result(Bool, Nil)

@external(erlang, "gloss_posix_ffi", "file_size")
pub fn file_size(path: String) -> Result(Int, Nil)

@external(erlang, "gloss_posix_ffi", "read")
pub fn read(file: File, at_most bytes: Int) -> Result(BitArray, Nil)
