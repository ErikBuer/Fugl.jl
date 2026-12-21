"""
    @gcsafe_syscall ccall(...)

Run one blocking `ccall` with the calling thread marked GC-safe, so a garbage collection started
elsewhere does not wait for it. The call's arguments must already be plain bits — pointers,
integers — converted outside, because nothing inside may allocate.
"""
macro gcsafe_syscall(call)
    return quote
        local ptls = ccall(:jl_get_ptls_states, Ptr{Cvoid}, ())
        local gc_state = ccall(:jl_gc_safe_enter, Int8, (Ptr{Cvoid},), ptls)
        local result = $(esc(call))
        ccall(:jl_gc_safe_leave, Cvoid, (Ptr{Cvoid}, Int8), ptls, gc_state)
        result
    end
end

"""
`stat(path)`, without holding up a garbage collection while the file system answers.
"""
function gcsafe_stat(path::AbstractString)::Base.Filesystem.StatStruct
    Sys.isunix() || return stat(path)
    buffer = fill!(Memory{UInt8}(undef, Int(ccall(:jl_sizeof_stat, Int32, ()))), 0x00)
    cpath = Base.cconvert(Cstring, path)
    result = GC.@preserve buffer cpath begin
        path_pointer = Base.unsafe_convert(Cstring, cpath)
        buffer_pointer = pointer(buffer)
        @gcsafe_syscall ccall(:jl_stat, Int32, (Cstring, Ptr{UInt8}), path_pointer, buffer_pointer)
    end
    return Base.Filesystem.checkstat(Base.Filesystem.StatStruct(path, buffer, result))
end

gcsafe_isfile(path::AbstractString)::Bool = isfile(gcsafe_stat(path))
gcsafe_isdir(path::AbstractString)::Bool = isdir(gcsafe_stat(path))

"""
A file opened for reading whose every read is a GC-safe `pread`: an `IO` to hand anything that
reads a stream — a WAV header parser, a converter reading blocks — so it can wait on a slow disk
without stopping the process. Reads from the size the file had when opened.
"""
mutable struct GcsafeFile <: IO
    path::String
    fd::Cint
    position::Int64
    size::Int64
    seekable::Bool  # A regular file, read with `pread`; anything else (a pipe) is read in order
end

const POSIX_O_RDONLY = Cint(0)

function GcsafeFile(path::AbstractString)
    Sys.isunix() || error("GcsafeFile is POSIX only")
    info = gcsafe_stat(path)
    size = Int64(filesize(info))
    cpath = Base.cconvert(Cstring, path)
    fd = GC.@preserve cpath begin
        path_pointer = Base.unsafe_convert(Cstring, cpath)
        @gcsafe_syscall ccall(:open, Cint, (Cstring, Cint), path_pointer, POSIX_O_RDONLY)
    end
    fd < 0 && throw(SystemError("opening $path", Libc.errno()))
    file = GcsafeFile(String(path), fd, 0, size, isfile(info))
    finalizer(close, file)
    return file
end

"""
Open `path`, call `f` with it, and close it whatever happens.
"""
function gcsafe_open(f::F, path::AbstractString) where {F}
    file = GcsafeFile(path)
    try
        return f(file)
    finally
        close(file)
    end
end

function Base.close(file::GcsafeFile)
    fd = file.fd
    fd < 0 && return nothing
    file.fd = -1
    # Closing a file on a network share can wait on the server too.
    @gcsafe_syscall ccall(:close, Cint, (Cint,), fd)
    return nothing
end

Base.isopen(file::GcsafeFile) = file.fd >= 0
Base.position(file::GcsafeFile) = file.position
Base.filesize(file::GcsafeFile) = file.size
Base.eof(file::GcsafeFile) = file.position >= file.size
Base.bytesavailable(file::GcsafeFile) = max(Int64(0), file.size - file.position)
Base.seek(file::GcsafeFile, offset::Integer) = (file.position=Int64(offset); file)
Base.seekstart(file::GcsafeFile) = seek(file, 0)
Base.seekend(file::GcsafeFile) = seek(file, file.size)
Base.skip(file::GcsafeFile, offset::Integer) = seek(file, file.position + offset)

"""
One read of up to `count` bytes at `offset`, retried when a signal interrupts it: a `pread` for a
regular file, a plain `read` — which ignores `offset`, the stream being where it is — for a pipe.
"""
function gcsafe_pread(file::GcsafeFile, destination::Ptr{UInt8}, count::Integer, offset::Int64)::Int
    isopen(file) || throw(ArgumentError("$(file.path) is closed"))
    fd = file.fd
    wanted = Csize_t(count)
    while true
        got = file.seekable ?
              @gcsafe_syscall(ccall(:pread, Cssize_t, (Cint, Ptr{UInt8}, Csize_t, Int64), fd, destination, wanted, offset)) :
              @gcsafe_syscall(ccall(:read, Cssize_t, (Cint, Ptr{UInt8}, Csize_t), fd, destination, wanted))
        got >= 0 && return Int(got)
        Libc.errno() == Libc.EINTR || throw(SystemError("reading $(file.path)", Libc.errno()))
    end
end

function Base.unsafe_read(file::GcsafeFile, destination::Ptr{UInt8}, count::UInt)
    done = 0
    while done < count
        got = gcsafe_pread(file, destination + done, count - done, file.position)
        got == 0 && throw(EOFError())
        done += got
        file.position += got
    end
    return nothing
end

function Base.read(file::GcsafeFile, ::Type{UInt8})
    byte = Ref{UInt8}(0)
    GC.@preserve byte unsafe_read(file, Base.unsafe_convert(Ptr{UInt8}, byte), UInt(1))
    return byte[]
end

function Base.read(file::GcsafeFile, count::Integer)
    bytes = Vector{UInt8}(undef, min(Int64(count), bytesavailable(file)))
    GC.@preserve bytes unsafe_read(file, pointer(bytes), UInt(length(bytes)))
    return bytes
end

"""
Everything from the position to the end — read until the file says there is no more, not up to
the size it had when opened, so a file still being written (or a pipe, whose size is nothing) is
read whole.
"""
function Base.read(file::GcsafeFile)
    bytes = UInt8[]
    chunk = Vector{UInt8}(undef, 1 << 16)
    while true
        got = GC.@preserve chunk gcsafe_pread(file, pointer(chunk), length(chunk), file.position)
        got == 0 && break
        append!(bytes, view(chunk, 1:got))
        file.position += got
    end
    file.size = max(file.size, file.position)
    return bytes
end

function Base.readbytes!(file::GcsafeFile, bytes::AbstractVector{UInt8}, count::Integer=length(bytes))
    taken = min(Int64(count), bytesavailable(file))
    length(bytes) < taken && resize!(bytes, taken)
    GC.@preserve bytes unsafe_read(file, pointer(bytes), UInt(taken))
    return Int(taken)
end

"""
`read(path)` — every byte of the file — without holding up a garbage collection.
"""
gcsafe_read(path::AbstractString)::Vector{UInt8} =
    Sys.isunix() ? gcsafe_open(read, path) : read(path)

"""
`read(path, String)`, without holding up a garbage collection.
"""
gcsafe_read_string(path::AbstractString)::String = String(gcsafe_read(path))

"""
The entries of `dir`, sorted by name, each knowing whether it is a folder from the listing itself
where the file system says (`gcsafe_entry_is_dir`), without holding up a garbage collection.
"""
function gcsafe_readdir(dir::AbstractString)::Vector{Base.Filesystem.DirEntry}
    Sys.isunix() || return Base.Filesystem._readdirx(dir)
    request = Libc.malloc(Base.Filesystem._sizeof_uv_fs)
    cdir = Base.cconvert(Cstring, dir)
    try
        err = GC.@preserve cdir begin
            dir_pointer = Base.unsafe_convert(Cstring, cdir)
            @gcsafe_syscall ccall(:uv_fs_scandir, Int32, (Ptr{Cvoid}, Ptr{Cvoid}, Cstring, Cint, Ptr{Cvoid}),
                C_NULL, request, dir_pointer, 0, C_NULL)
        end
        err < 0 && Base.uv_error("readdir($(repr(dir)))", err)
        entries = Base.Filesystem.DirEntry[]
        entry = Ref{Base.Filesystem.uv_dirent_t}()
        # The listing is in memory now: walking it waits on nothing.
        while Base.UV_EOF != ccall(:uv_fs_scandir_next, Cint, (Ptr{Cvoid}, Ptr{Base.Filesystem.uv_dirent_t}), request, entry)
            push!(entries, Base.Filesystem.DirEntry(String(dir), unsafe_string(entry[].name), entry[].typ))
        end
        Base.Filesystem.uv_fs_req_cleanup(request)
        return sort!(entries; by=entry -> entry.name)
    finally
        Libc.free(request)
    end
end

"""
Whether a listed entry is a folder: from the listing where it says, otherwise — a link, or a file
system that does not say — from a GC-safe `stat` of it.
"""
function gcsafe_entry_is_dir(entry::Base.Filesystem.DirEntry)::Bool
    entry.rawtype == Base.Filesystem.UV_DIRENT_DIR && return true
    entry.rawtype in (Base.Filesystem.UV_DIRENT_LINK, Base.Filesystem.UV_DIRENT_UNKNOWN) || return false
    return gcsafe_isdir(joinpath(entry.dir, entry.name))
end

"""
Whether a listed entry is a file, as `gcsafe_entry_is_dir` decides a folder.
"""
function gcsafe_entry_is_file(entry::Base.Filesystem.DirEntry)::Bool
    entry.rawtype == Base.Filesystem.UV_DIRENT_FILE && return true
    entry.rawtype in (Base.Filesystem.UV_DIRENT_LINK, Base.Filesystem.UV_DIRENT_UNKNOWN) || return false
    return gcsafe_isfile(joinpath(entry.dir, entry.name))
end
