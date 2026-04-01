-module(gloss_posix_ffi).

-export([open/2, write/2, read/2, close/1, open_directory/1, close_directory/1, read_directory/1, is_directory/1, file_size/1]).

open(Path, Mode) ->
    Flags = case Mode of
        read -> [o_rdonly];
        write -> [o_wronly, o_creat];
        append -> [o_append, o_creat]
    end,
    case atomvm:posix_open(Path, Flags, 16#700) of
        {ok, File} -> {ok, File};
        {error, _} -> {error, nil}
    end.

open_directory(Path) ->
    case atomvm:posix_opendir(Path) of
        {ok, Directory} -> {ok, Directory};
        {error, _} -> {error, nil}
    end.

is_directory(Path) ->
    case atomvm:posix_stat(Path) of
        {ok, #{st_mode := Mode}} -> {ok, Mode band 8#0170000 == 8#0040000};
        {error, _} -> {error, nil}
    end.

file_size(Path) ->
    case atomvm:posix_stat(Path) of
        {ok, #{st_size := Size}} -> {ok, Size};
        {error, _} -> {error, nil}
    end.

close_directory(Directory) ->
    case atomvm:posix_closedir(Directory) of
        ok -> {ok, nil};
        {error, _} -> {error, nil}
    end.

read_directory(Directory) ->
    case atomvm:posix_readdir(Directory) of
        {ok, {dirent, _, Name}} -> {ok, Name};
        {error, _} -> {error, nil};
        eof -> {error, nil}
    end.

write(File, Content) ->
    case atomvm:posix_write(File, Content) of
        {ok, _} -> {ok, nil};
        {error, _} -> {error, nil}
    end.

read(File, Bytes) ->
    case atomvm:posix_read(File, Bytes) of
        {ok, Content} -> {ok, Content};
        eof -> {error, nil};
        {error, _} -> {error, nil}
    end.

close(File) ->
    case atomvm:posix_close(File) of
        ok -> {ok, nil};
        {error, _} -> {error, nil}
    end.
