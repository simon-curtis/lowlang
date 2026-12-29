# Standard library modules

The detail of each module in the `## Standard library` table of [design.md](design.md). The website shows a section on the module's page, under the summary from the table.

## std/sys

Besides the prelude, it is the only standard library module that calls `__syscall`. Its Windows files call none. It owns every syscall number, flag, errno and structure layout. It exposes typed wrappers. The wrappers repeat an interrupted call and fail with an `io.Error`, so callers match `io.Error` variants.

### Descriptors

`FdHandle` is a copyable view. An `io.Guard` coordinates its closing. The droppable `Fd` owns one.

These functions park the green thread while a non-blocking descriptor is not ready:

- `read`
- `write`
- `write_all`
- `stream`
- the `_on` forms on a view

These descriptor functions also exist:

- `pipe`
- `pipe_for_child`
- `open_pipe`
- `listen_pipe`
- `accept_pipe`
- `set_nonblocking`
- `try_read`
- `try_write`
- `wait_input`

| Function | Named pipe end |
| --- | --- |
| `open_pipe` | A client end of an existing Windows named pipe. |
| `listen_pipe` and `accept_pipe` | The server end: an instance of a named pipe that only the current user can open, and a wait for its client. |

All three are `Unsupported` on Linux.

### Files and processes

| Area | Functions |
| --- | --- |
| Files | `open` with an `Open` mode, `stat`, `fstat`, `access`, `chmod`, `chown`, `set_times`, `set_exact_times`, `unlink`, `rmdir`, `mkdir`, `rename`, `symlink`, `link`, `readlink`, `statfs`, `lock`, `seek`, `fsync`, `ftruncate`, `list_dir`, `random_bytes`, and `memory_file` and `seal`, which make an in-memory file and seal it against changes |
| Processes | `fork_exec`, `reap`, `poll_child`, `kill`, `kill_group`, signal dispositions and handlers, identity, working directory, `arguments`, `environment`, `executable_path`, anonymous and executable memory, `map_fork_marker` (a page that reads 0 in a forked child) and `exit_process` |

#### Links and times of a file

`stat` and `fstat` return a `Stat`. `FileTime` holds `seconds` and `subsec_nanos`.

| Field | What it holds |
| --- | --- |
| `links` | The number of names the file has. It is `-1` when the system does not tell, as for a pipe, socket or console on Windows, and `0` for an open file whose last name was removed. |
| `accessed` and `modified` | Whole seconds since the Unix epoch, rounded toward negative infinity. |
| `accessed_subsec_nanos` and `modified_subsec_nanos` | The nanoseconds after that second, from `0` to `999999999`, before 1970 too. They are multiples of 100 on Windows. |

To compare two times, compare the seconds and then the nanoseconds.

| Function | What it sets |
| --- | --- |
| `set_times` | Whole seconds, with the nanoseconds set to zero. |
| `set_exact_times` | A `FileTime` for each time. It fails with `Invalid` when `subsec_nanos` is outside its range. |

Both leave a time that is `none` as it is, and stamp a symbolic link itself when `follow` is `false`. On Windows both fail with `Invalid` for a time that is not after the start of 1601.

### Job control

These functions let a shell run each job in its own process group and hand it the terminal. On Windows they fail with `Unsupported`. The exceptions are `process_group`, which returns the process id, and `poll_child`, which reports only an ended child.

| Function | What it does |
| --- | --- |
| `process_group` and `set_process_group` | Read the caller's process group and move a process into a group. |
| `foreground_group` and `set_foreground_group` | Read and set the foreground process group of a terminal. Setting it blocks `SIGTTOU`, so a caller in the background is not stopped. |
| `poll_child` | Reports a `ChildEvent` without waiting: `Ended`, `Stopped` or `Continued`. The process descriptor becomes readable only when the child ends. So a caller watches `SIGCHLD` to learn of a stop. |

`Launch.process_group` places the child in a group before the program runs, and `Launch.foreground` gives that group the terminal.

On Windows a process group of `0` or more is a job object that holds the child and every process it starts. `kill_group` suspends the job for `SIGSTOP`, `SIGTSTP`, `SIGTTIN` and `SIGTTOU`, and `SIGCONT` resumes it. A child with no foreground terminal starts a new console process group, so it ignores Ctrl-C.

### Error numbers

| Function | Description |
| --- | --- |
| `error_message` | Turns an error number into the system's message text. |
| `os_code` | Gives the error number behind an `io.Error` (see `std/os`). |

### Memory mappings

`map_file` and `map_memory` make file and anonymous mappings. They take a `MapMode` (`ReadOnly`, `Shared` or `Private`) and return a `MapView`. `sync_view`, `advise_view` and `unmap_view` act on the view.

The view's offsets are a multiple of `map_granularity`, which is a page on Linux and 64 KiB on Windows.

On Windows a view comes from `CreateFileMappingW` and `MapViewOfFile`. There the functions work as follows:

| Function | On Windows |
| --- | --- |
| `sync_view` | `FlushViewOfFile` plus `FlushFileBuffers` through a duplicate of the file handle |
| `advise_view` | `PrefetchVirtualMemory` for `WillNeed` and nothing otherwise |

### Resource limits

| Function | Description | Fails with `Unsupported` on |
| --- | --- | --- |
| `get_rlimit` and `set_rlimit` | They call `prlimit64`. | Windows |
| `job_limits` | Reads the job object of the process on Windows. | Linux |

### Sockets

The socket functions are:

- `socket`
- `socketpair`
- `bind`
- `listen`
- `accept`
- `connect`
- `finish_connect`
- `recv`
- `send`
- `recv_from`
- `send_to`
- `write_view`
- `wait_socket`
- `wait_socket_until`
- `set_option`
- `get_option`
- `interface_index`
- `interfaces`
- multicast membership

| Function | Description |
| --- | --- |
| `recv_from_with_fd` and `send_to_with_fd` | A datagram with a descriptor passed as `SCM_RIGHTS`. |
| `recv_with_fds` and `send_with_fds` | Descriptors passed over a stream through `SCM_RIGHTS`, failing with `Unsupported` on Windows. |
| `exclusive_address` | `SO_EXCLUSIVEADDRUSE` on Windows, nothing on Linux. |

### Network interfaces

`interfaces` returns each network interface as an `Interface`. It holds these fields:

- the name
- the kernel index
- the `up`, `loopback` and `multicast` flags
- the IPv4 and IPv6 addresses

The addresses are `InterfaceAddress` values of address bytes and prefix length.

- On Linux it sends an `RTM_GETLINK` and an `RTM_GETADDR` dump request over a blocking `NETLINK_ROUTE` socket and reads the replies.
- On Linux it matches addresses to links by index, taking `IFA_LOCAL` before `IFA_ADDRESS`.
- On Linux it reads the name from `IFLA_IFNAME` and the flags from `IFF_UP`, `IFF_LOOPBACK` and `IFF_MULTICAST`.
- On Linux it fails with the error number of an `NLMSG_ERROR` reply.

On Windows it calls `GetAdaptersAddresses` for `AF_UNSPEC` and skips the anycast, multicast and DNS server lists:

- On Windows it grows the buffer while the call reports `ERROR_BUFFER_OVERFLOW`.
- On Windows it reads the adapter list and each adapter's unicast list at their documented 64-bit offsets. It converts every pointer to an offset into the returned buffer and checks it against the bounds.

The fields come from these values on Windows:

| Field | On Windows |
| --- | --- |
| Name | The adapter's `FriendlyName` |
| Index | `IfIndex` or `Ipv6IfIndex` when that is 0 |
| `up` | An operational status of `IfOperStatusUp` |
| `loopback` | An `IfType` of 24 |
| `multicast` | The absence of `IP_ADAPTER_NO_MULTICAST` |
| Prefix length | `OnLinkPrefixLength` |

### Terminals and inotify

The terminal functions are `termios`, `raw_mode`, `with_modes`, window size and `open_pty`. The inotify functions are `inotify_init`, `inotify_add` and `inotify_remove`.

### Input log

`record_inputs(fd)` makes `record(op, name)` write one line `<op> <len> <name>` to the descriptor `fd` for each file-system and environment input the process reads. A negative `fd` stops it.

Leaving a descriptor that is logging writes `redirect 0 ` to it, so its reader knows the log is incomplete.

`record` does nothing while logging is off. It writes each line in one call under a lock and ignores write errors. The state is the module's `__static_block`.

These functions record the path as the caller passed it:

- `open` records `open`
- `stat`, `access`, `statfs` and `inotify_add` record `stat`
- `list_dir` records `list`
- `readlink` records `readlink`
- `fork_exec` records `exec`

`std/os` records `chdir`, `env` (`getenv`) and `environment` (`environ`, with an empty name).

Writes that do not open a file record nothing. These functions are examples:

- `unlink`
- `rename`
- `mkdir`
- `chmod`
- `set_times` and `set_exact_times`

### Performance measurement

`std/perf` wraps these measurement functions:

| Function | Description |
| --- | --- |
| `perf_open` | Opens a `PerfEvent` on a process. |
| `perf_count` | Reads a counting one. |
| `child_usage` | Peeks at an ended child's `ChildUsage`. |
| `set_affinity` | Restricts a thread to a mask of processors. |

On Windows they fail with `Unsupported`, and `child_usage` is `none`.

## std/io

- `Stream`, a copyable struct of `read`, `write` and `close` closures that views a resource.
- `Guard` and `Lease` (`guard`, `enter`, `retire`), the shared state that makes a closed descriptor fail with `NotConnected` instead of reaching a reused descriptor.
- A buffered `Reader` over a stream, or over a buffer with `bytes_reader`. It has these functions:
  - `read_line`, `read_line_limited`, `read_exact`, `read_up_to` and `read_some`
  - `read_byte`, `buffered` and `fill`
  - The buffer starts at 16384 bytes and `fill` doubles it when it is full of unconsumed bytes, so `read_line` returns a line of any length. `read_line_limited` fails with `TooLarge` past a byte limit, and is the one to use on input from a peer that is not trusted.
- `write_all`, `read_all`, `buffer(n)`, `copy`, and the fixed-width integer codec in both byte orders.
- A `Cursor` over a buffer, which fails with `Error` on a short read. It has these functions:
  - `cursor` makes a cursor over a buffer
  - `take`, `take_u8`, `take_be16` and `take_prefixed` read from it
  - `left`, `position`, `remaining` and `finish` check how far it has read
- `put_prefixed`, which appends bytes behind a big-endian length of `width` bytes.

| Operation | Functions |
| --- | --- |
| Reads as `i64` | `be16`, `be24`, `be32`, `be64` and the `le` forms |
| Reads as unsigned types | `u16_be`, `u32_be`, `u64_be` and the `_le` forms |
| Reads of any width from 1 to 8 bytes as `u64` | `uint_be` and `uint_le` |
| Work over a `str` | `u16_le_str`, `u32_le_str` and `u64_le_str` |
| Appends | `put_be16` through `put_be64`, `put_le16` through `put_le64`, and `put_be` and `put_le` for any width up to 8 bytes |
| In-place stores | `set_be16` through `set_be64` and `set_le16` through `set_le64` |

## std/file

| Receiver | Functions |
| --- | --- |
| On a `File` | `read`, `write`, `write_all`, `seek`, `sync`, `truncate`, `close`, `info` and `stat` |
| On a `FileHandle` | `read_on`, `write_on`, `write_all_on`, `close_on` and `stream_on` |
| Whole files and directories | `exists`, `read_file`, `read_text`, `write_file`, `write_text`, `remove`, `remove_dir`, `rename`, `mkdir`, `mkdir_all`, `list` and `stream` |

### Reading whole files

`read_file` sizes its buffer from the size of the file. A file that reports no size, such as one under `/proc`, goes into a 64 KB buffer. The buffer doubles when it is full.

### Permission bits

These functions take permission bits as an argument: `create_mode`, `write_file_mode`, `write_text_mode`, `mkdir_mode` and `mkdir_all_mode`.

| Creators | Permission bits |
| --- | --- |
| `create_mode`, `write_file_mode`, `write_text_mode`, `mkdir_mode` and `mkdir_all_mode` | Taken as an argument |
| The other creators | `0o644` for files and `0o755` for directories |

The process umask filters all of them. `chmod` is not filtered.

### Locks and removal

| Function | Description |
| --- | --- |
| `try_lock` and `unlock` | Advisory `flock` locks. When another descriptor holds the lock, `try_lock` returns `false` instead of waiting. |
| `remove_all` | Removes a tree without following symbolic links. |

### Temporary files and directories

| Function | Description |
| --- | --- |
| `temp_dir` | Creates a private directory under `os.temp_dir_path()`. That is `TMPDIR` when set and `/tmp` otherwise. |
| `temp_file(dir, pattern)` | Creates a uniquely named file with `O_EXCL` and mode `0600`. Returns a droppable `TempFile`. Dropping it closes and removes the file, unless you call `keep`. |
| `temp_dir_pattern` | Makes a `0700` directory the same way. |

`temp_file` and `temp_dir_pattern` use that directory when `dir` is empty. All three draw the random name suffix from `getrandom`.

### Paths and separators

`child_path` joins a directory and an entry name.

| Function | On Windows |
| --- | --- |
| `mkdir_all`, `child_path` and the `temp_file` and `temp_dir_pattern` name check | Treat `\` as a separator as well as `/`. |
| `mkdir_all` | Never creates a drive (`C:\`), share (`\\server\share\`) or verbatim (`\\?\C:\`) prefix. |

The separator and volume rules come from `std/filepath`. `copy` and `walk` also use them to take apart the paths you give them.

### More file functions

`Info` also carries these fields:

- `regular` and `link`
- `accessed`, `accessed_subsec_nanos` and `modified_subsec_nanos`
- `uid` and `gid`
- `device`, `inode` and `links`

The module has these further functions:

- `lstat`, `is_dir`, `is_file` and `is_symlink`
- `symlink`, `link`, `readlink` and `realpath`
- `chown`, `lchown` and `set_times`
- `disk_usage` and `read_dir_info`

| Function | Description |
| --- | --- |
| `walk` | A sorted depth-first walk. It uses `lstat` and never descends into symbolic links. Its callback returns `Continue`, `Skip` or `Stop`. |
| `glob` | Matches each segment with `path.matches` and supports `**`. |
| `copy` and `copy_dir` | Keep file modes and recreate symbolic links. |

### Memory mappings

| Function | Description |
| --- | --- |
| `map` | Maps a range of an open file. |
| `map_anonymous` | Maps a region of zeros. |

Each function takes a `MapMode` (`ReadOnly`, `Shared` or `Private` copy-on-write) and returns a droppable `Mapping`. Its `data` is a `u8[]` over memory outside the heap of the collector. So the collector neither scans nor moves it, and it stays valid until the `Mapping` is dropped or `unmap` releases it.

A copy of `data` that the program uses afterwards panics with `invalid memory access`. A write to a `ReadOnly` mapping panics the same way. A `push` onto a copy reallocates on the heap.

| Range | Behaviour |
| --- | --- |
| `offset` | Need not be aligned. The mapping starts at the enclosing page (Linux) or 64 KiB boundary (Windows), and `data` begins at `offset`. |
| A `length` of `0` | Maps to the end of the file. |
| A range that leaves the file | `Invalid`. |
| An empty range | Gives an empty `data` with nothing to release. |

| Function | Takes | Uses |
| --- | --- | --- |
| `sync_map` | `Wait` or `Queue` | `msync`, or on Windows `FlushViewOfFile` and, for `Wait`, `FlushFileBuffers` |
| `advise_map` | `Normal`, `Random`, `Sequential`, `WillNeed` or `DontNeed` | `madvise`, or on Windows `PrefetchVirtualMemory` for `WillNeed` and nothing for the rest |

## std/file/watch

`watch` and `watch_with` take paths and `Options` (`recursive`, `access`). They return a droppable `Watcher` with a copyable `WatcherHandle`.

The functions on a watcher are `add`, `remove`, `next`, `events` and `stop`.

| Function | Description |
| --- | --- |
| `next` | Parks the green thread until an `Event` (`watched`, `name`, `path`, `kind`, `dir`, `cookie`) arrives. |
| `events` | A `chan[Event]` that a forwarding green thread feeds. |

`Kind` has these variants:

- `Created`, `Modified` and `Deleted`
- `MovedFrom` and `MovedTo`
- `Attrib`
- `Closed` and `ClosedUnmodified`
- `Opened` and `Accessed`
- `SelfDeleted` and `SelfMoved`
- `Overflow`

## std/net

### Addresses

`Addr` holds an IPv4 or IPv6 address. These functions work on addresses:

- `parse_ip` and `format_ip`
- `unmap`, which returns the IPv4 bytes of an IPv4-mapped IPv6 address
- `parse_addr` and `format`
- `in_network`, which tests an address against a CIDR prefix
- `is_global`, which returns false for addresses that the IANA special-purpose registries mark as not globally reachable, and for multicast

### Types

The droppable types are `Listener`, `Conn` and `Socket`. Each has a copyable `ListenerHandle`, `ConnHandle` or `SocketHandle` in its `handle` field.

| Function | Description |
| --- | --- |
| `adopt` and `detach` | Convert between a `ConnHandle` and a `Conn`. |
| `adopt_socket` and `detach_socket` | Convert between a `SocketHandle` and a `Socket`. |
| `inherit` | Makes a `Conn` of a socket descriptor the process was started with. |
| `inherit_listener` | Makes a `Listener` of a listening socket a parent process left open, such as one named in `process.Command.keep`. A socket is taken once. |

### TCP

TCP has these functions:

- `listen` and `accept`
- `connect` and `dial`, and their `_within` forms with a connect timeout
- `interface_index` and `interfaces`

| Function | Description |
| --- | --- |
| `accept_handle` | Returns the connection's view for a green thread to adopt. |
| `connect_through` | Binds the socket to a network interface first. |
| `connect_first` | Tries a list of addresses in order through an optional interface. |

### Network interfaces

`interfaces` lists the machine's network interfaces as `Interface` values. Each value holds these fields:

- `name`
- `index`
- `up`
- `loopback`
- `multicast`
- `addresses`

`interfaces` fails with an `io.Error` when the system's tables cannot be read. Each address is an `InterfaceAddr`. It holds the same `ip` bytes that `parse_ip` returns, and a `prefix` length.

### Connection I/O

| Where | Functions |
| --- | --- |
| On a connection | `read`, `write`, `write_all`, `close`, `shutdown_write`, `set_nodelay`, read and write timeouts and `stream` |
| On the view | `read_on`, `write_on`, `write_all_on`, `close_on` and `stream_on` |

### UDP

| Where | Functions |
| --- | --- |
| UDP | `bind_udp`, `send_to`, `receive_from` and `close_socket` |
| On the view | `send_to_on`, `receive_from_on` and `close_socket_on` |

A `SocketHandle` has separate `fd` and `out` descriptors, so one green thread can wait to receive while another waits to send. Closing the socket fails a waiting receive with `NotConnected`.

### Unix datagram sockets

Unix datagram sockets use the same functions.

| Function | Description |
| --- | --- |
| `bind_unix_datagram` | Binds a pathname or abstract name and unlinks the file when closed. |
| `unix_datagram` | Makes a sender with no name, whose datagrams `receive_from` reports with an empty `Addr`. |
| `send_to_with_fd` and `receive_from_with_fd` (with `_on` forms) | Pass a descriptor along with a datagram. |

### Name lookup

`lookup` returns the addresses of a host through `resolve` with `system_resolver`. So it tries an IP literal, the hosts file, `localhost` and then DNS. It fails with `NotFound` when the name does not exist or has no address.

A `Resolver` carries these parts:

- the servers
- the search list
- the `ndots` setting
- the timeout
- the number of attempts
- the rotation setting
- the EDNS(0) setting
- the TCP-only setting
- an optional `cancel.Token`
- the `pick` function that `lookup_srv` draws from

| Function | Description |
| --- | --- |
| `resolver` | Takes a `ResolverConfig` from `resolver_config`. |
| `system_resolver` | Reads `system_config`. |
| `resolve` | Fails with a `dns.Error`, which is `NoSuchName`, `NoData`, `ServerFailure`, `FormatError`, `NotImplemented`, `Refused` or `Io`. |

These functions return typed records:

- `lookup_mx`, ordered by preference
- `lookup_txt`
- `lookup_srv`, ordered by priority and a weighted shuffle (RFC 2782)
- `lookup_caa`
- `lookup_ptr`
- `lookup_cname`
- `lookup_ns`

### Resolver configuration

`parse_resolv_conf` reads these lines:

- `nameserver`, up to three, IPv4 or IPv6
- `search`
- `domain`
- `options ndots timeout attempts rotate edns0 use-vc`

`LOCALDOMAIN` and `RES_OPTIONS` override the file.

The search list follows `ndots`:

| Name | Tried |
| --- | --- |
| A name with at least that many dots | As given first |
| A name with a trailing dot | Only as given |

| Target | Reads |
| --- | --- |
| The Linux target | `/etc/resolv.conf` and `/etc/hosts` |
| The Windows target | Up to three servers and the primary domain from `GetNetworkParams`, and the hosts file under the system directory |

`std/net/dns` holds the message codec.

### Unix addresses

An `Addr` with an empty `ip` is a Unix address. Abstract names start with `@` or NUL. A listener unlinks its pathname when closed.

| Function | Description |
| --- | --- |
| `listen_unix`, `connect_unix`, `connect_unix_within` and `socketpair` | Return the same `Listener` and `Conn`. |
| `peer_credentials` | Returns the peer's credentials. |
| `read_with_fds` and `read_with_fds_on` | Return an `FdRead` (the byte count and the descriptors that arrived with them). |
| `write_with_fds` and `write_with_fds_on` | Attach descriptors to a write. |

The caller closes the received descriptors with `sys.close_fd`.

### Listen options

`listen_with` and `bind_udp_with` take `ListenOptions` (`reuse_addr`, `reuse_port`, `backlog`). `listen` sets `reuse_addr` and `bind_udp` does not, so no two UDP sockets share a port unless both ask for it.

### Socket options and multicast

| Area | Functions |
| --- | --- |
| Socket options | `set_keepalive` and `set_buffer_sizes` |
| UDP multicast | `join_group`, `leave_group`, `set_multicast_ttl`, `set_multicast_loop` and `set_multicast_interface` |

### Dialers

| Name | Description |
| --- | --- |
| `Dialer` | A function value that makes a connection. |
| `direct_dialer` | The plain one. |

## std/net/restart

Starts a server again after it ends abnormally. The process that calls `serve` keeps the listeners and UDP sockets, and it watches the server. The server is the same executable. It starts with the same arguments, environment and standard streams. It takes each socket by the address or path that its own call asks for. Both run the same `main`:

```
fn main() ! io.Error {
    using l = restart.listen("0.0.0.0", 8080)?
    restart.serve(restart.Kept { listeners: [l.handle] }, fn(kept: restart.Kept) ! io.Error {
        http.serve_on(kept.listeners[0], handler)?
    })?
}
```

| Name | Description |
| --- | --- |
| `listen` and `listen_with` | Listen as `net.listen` and `net.listen_with` do in the watching process. In the server they take the socket given to `serve` that is bound to the same address and, when the port is not 0, the same port. They fail with `Invalid` when no socket matches, when more than one matches or when the matching one is already taken. |
| `serve` and `serve_with` | Run the function on a `Kept` in the server. In the watching process they start the server with its listeners and sockets and wait for it. |
| `listen_unix` | Listens as `net.listen_unix` does in the watching process. The server takes the listener bound to the same path. The watching process owns the socket file. |
| `bind_udp` | Binds as `net.bind_udp` does in the watching process. The server takes the socket bound to the same address and port. Datagrams that arrive while no server runs wait in the socket's buffer. |
| `Kept` | `listeners` and `sockets` hold the handles that the watching process keeps open. `secret` holds 32 bytes that every server of one watching process receives alike. It is empty on Windows. |
| `worker` | Whether this process is the server. Code that must run once, such as a migration, runs where it is false. |
| `Options` | `first_pause` (100), `longest_pause` (5000), `settled` (10000) and `grace` (10000), in milliseconds. |

- When the server exits with status 0, `serve` returns in the watching process.
- The server ends any other way. That includes a panic, which exits with status 2, another status, a failing function or a signal. Then the watching process starts it again after a pause. The pause is `first_pause`. It doubles up to `longest_pause` while the server keeps ending before it has run for `settled`.
- When `Terminate` or `Interrupt` reaches the watching process on Linux, the server receives `Terminate`. The watching process kills the server if it has not ended `grace` later, and `serve` returns.
- When the watching process ends for any other reason, the server ends with it.
- When the first server ends abnormally after a `listen`, `listen_unix` or `bind_udp` call found no socket of its own, `serve` fails with `Invalid`. A later server that does so is started again.

A QUIC server runs on a kept UDP socket through `quic.listen_on(kept.sockets[0], kept.secret, config)`. The secret reaches each server on a pipe that `serve` reads and closes. So it is in no environment, and no process the server starts afterwards can read it.

A new connection reaches the next server. A connection that the ended server held fails with `Reset` when the client next sends a packet. A connection that sends nothing ends at its idle timeout. `Config.keep_alive` on the client shortens that timeout to the next ping.

On Windows `serve` fails with `Unsupported` for a Unix listener or a UDP socket.

The listening sockets stay open in the watching process. So a connection that arrives while no server runs waits in the listen queue. The next server accepts it.

This is recovery, not isolation. A panic in one handler ends the whole server. Every request in flight in it is lost, and its clients see their connections closed. The next server starts with empty memory. Sessions, caches, rate limit counts and an in-memory session revocation store are gone. So a session revoked before the panic is accepted again, unless the store is outside the process, as `web.file_session_store` is.

The watching process writes nothing. The server's standard output and standard error are the watching process's, so a panic message appears there. The server shares the watching process's standard input. On Windows the watching process ends the server at once when it is interrupted, without `grace`. Windows support is experimental.

## std/net/sntp

`request` writes the 48-byte version 4 client packet.

`parse` checks a reply against the `Stamp` that the client sent. It checks, in order:

1. the length
2. mode 4
3. version
4. the originate timestamp
5. kiss-o'-death (stratum 0, with the code as `KissOfDeath`)
6. a leap indicator of 3
7. stratum 1 to 15
8. a nonzero transmit timestamp

It then returns a `Reply` with the offset and delay in nanoseconds:

| Value | Formula |
| --- | --- |
| Offset | `((t2 - t1) + (t3 - t4)) / 2` |
| Delay | `(t4 - t1) - (t3 - t2)` |

A `Stamp` is the 32-bit seconds and 32-bit fraction of an NTP timestamp. `to_stamp` and `to_unix_nanos` convert it with the era rule of section 3. So seconds with the top bit clear count from 2036-02-07T06:28:16Z. These conversions cover times from 1968 to 2104.

`query` resolves a host and sends one request from its own UDP socket. The low 8 bits of the transmit stamp are random. It ignores datagrams from other sources. It tries the next address when one fails with `Io`.

`Options` sets the port, an overall timeout, the clock that supplies `t1` and `t4`, and a cancellation token that ends the wait with `Io(Aborted)`.

## std/net/punycode

`decode` reads back what `encode` writes. Both fail with `Error`, which has these variants:

- `Overflow`
- `InvalidUtf8`
- `BadDigit`
- `Truncated`
- `InvalidCodePoint`

## std/net/idna

`to_unicode(domain, Options)` returns a `Unicode` that holds the converted text and the first error. `Options` has these flags. All are `true` by default, except `transitional`, which is `false`.

- `check_hyphens`
- `check_bidi`
- `check_joiners`
- `use_std3_ascii_rules`
- `verify_dns_length`
- `transitional`

## std/net/publicsuffix

`registrable_domain` returns the eTLD+1 and `is_public_suffix` returns a `bool`. `public_suffix`, `registrable_domain` and `is_public_suffix` all take `Rules.All` or `Rules.Icann`. Names go in and come back in the form the caller wrote: ASCII, `xn--` or Unicode. The functions match names through `std/net/idna`. `list_version` and `list_commit` report the embedded list.

## std/quic

`Config` holds these settings:

- the `tls.Config` (ALPN required)
- idle and handshake timeouts
- keep-alive
- the flow control and stream limits advertised to the peer
- `max_send_buffer` (2 MiB), the unacknowledged stream data a connection holds before `write` parks
- `send_timeout` (60 seconds), the time the peer has to acknowledge 64 KiB of that data before the connection closes
- `retry`

| Function | Description |
| --- | --- |
| Server: `listen` | Returns a droppable `Listener` with a copyable `ListenerHandle`. |
| Server: `accept` and `accept_handle` | Wait for an established connection. |
| Client: `dial`, `dial_handle`, `connect` and `connect_handle` | Complete the handshake before returning. |

Server: `close_listener` and `close_listener_on`.

The droppable `Connection` closes with code 0 when it is released. Its `*ConnectionHandle` holds the negotiated `protocol`, the addresses, `group`, `suite` and `peer_certificates`. Once the connection ends, it also holds `close_code`, `close_reason`, `closed_by_peer` and `application_close`.

These functions work on a connection:

- `adopt` and `detach`
- `close_connection` and `close_on`
- `stats` and `stats_on`, which return a `Stats` snapshot
- `update_keys` and `update_keys_on`

| Function | Description |
| --- | --- |
| Streams: `open_stream`, `open_uni_stream`, `accept_stream` and `accept_uni_stream` with `_on` forms | Return a copyable `Stream`. |
| `read`, `write`, `finish`, `reset`, `stop` and `stream` | `stream` adapts a `Stream` to an `io.Stream`. |

`listen_on` starts a server on a UDP socket the caller bound, with a 32-byte reset key. When a server takes the place of another on the same socket with the same key, it answers the other server's connections with stateless resets. Their clients accept those resets.

## std/quic/wire

- A bounds-checked `Cursor` with varints and packet numbers
- `parse_header` for long and short headers
- `version_negotiation`
- packet protection (`keys`, `initial_keys`, `next_keys`, `seal`, `open`, `peek_key_phase`) with header protection
- Retry packets and their integrity tag (`retry_packet`, `retry_tag`, `retry_valid`)
- the frames as one `Frame` enum (`parse_frames`, `put_frame`, `frame_size`, `put_stream_frame`, `ack_eliciting`, `ack_delay_ns`)
- transport parameters (`encode_parameters`, `decode_parameters`)
- the transport error codes

Every parser fails `Malformed` on hostile input and never panics.

## std/quic/recovery

The module does these jobs:

- keeps the RTT estimate
- declares packets lost by packet and time thresholds
- runs the probe timeout and NewReno with persistent congestion
- answers `can_send`, `deadline` and `pto_duration`

`skip` records a packet number left unsent. An ACK that covers one fails `Malformed`.

## std/net/dns

`Message` holds these parts:

- the header flags
- the 12-bit `rcode` (the extended bits come from the OPT record)
- `questions`
- the answer, authority and additional `Record`s

The `data` of a `Record` is a `Data`, which is one of these variants:

- `A`
- `Aaaa`
- `Ns`
- `Cname`
- `Ptr`
- `MxData`
- `Txt`
- `SrvData`
- `SoaData`
- `CaaData`
- `Opt`, with `EdnsOption`s
- `Raw`, for a type the module does not know, which keeps its bytes

In an OPT record, the class is the UDP payload size and the ttl is the version and flags.

| Function | Description |
| --- | --- |
| `encode` | Writes a message with name compression. It fails with `Invalid` or `TooLarge` for a label over 63 bytes, a name over 255 octets or a field that does not fit. It does not compress SRV targets. |
| `decode` | Follows compression pointers that point strictly backwards, at most 127 per name. It fails `Malformed` on a loop, a forward pointer, a reserved label type, a bad length or a record whose data does not fill its length. |
| `decode_head` | Reads the header and questions only. |
| `query` | Builds a recursive query with an OPT record when the payload size is positive. |
| `reverse_name` | Returns the `in-addr.arpa` or `ip6.arpa` name of an address. |
| `same_name` | Compares names and ignores ASCII case. |
| `order_mx` | Sorts by preference. |
| `order_srv` | Applies the RFC 2782 weighted selection through a `pick` function. |

A decoded message shares no memory with its input. `decode` ignores trailing bytes.

Names are strings without a trailing dot (`.` for the root) with `\.`, `\\` and `\DDD` escapes.

`Error` is one of these variants:

- `NoSuchName`
- `NoData`
- `ServerFailure`
- `FormatError`
- `NotImplemented`
- `Refused`
- `Io`

The type, class and rcode numbers are constants.

## std/socks

`tunnel` and `tunnel4a` run over an existing connection. `dialer` and `dialer4a` return a `net.Dialer`.

The proxy resolves the target name.

## std/ssh

These functions each return a droppable `Connection`:

- `client`
- `dial`
- `dial_through` (ProxyJump)
- `serve_stream`
- `serve`
- `serve_on`

The `handle` of a `Connection` is the copyable `*ConnectionHandle`. Dropping the `Connection` stops the reader and fails pending requests.

| Type | Description |
| --- | --- |
| `ClientConfig` | Holds the user, the host key callback, the `AuthMethod` list (`NoAuth`, `Password`, `PublicKey`, `KeyboardInteractive`), the rekey limits and `handshake_timeout`. |
| `ServerConfig` | Holds the host keys, the `ServerAuth` callbacks, the channel and global request handlers and the same limits. |
| `Channel` | A droppable `Channel` has `read_on`, `write_on`, `write_stderr_on`, `close_write_on`, `stream` and `wait_exit_on`. |

| Area | Functions |
| --- | --- |
| Sessions | `open_session`, `open_session_on`, `exec`, `exec_on`, `shell_on`, `subsystem_on`, `open_subsystem`, `pty_on`, `env_on`, `window_change_on`, `signal_on`, and on the server `next_request_on`, `answer_on`, `parse_exec`, `parse_pty`, `parse_env`, `send_exit_status_on` and `send_exit_signal_on` |
| Forwarding | `direct_tcpip`, `direct_tcpip_on`, `direct_streamlocal`, `listen_local`, `listen_remote`, `accept_forward`, `cancel_forward`, `relay`, `serve_direct_tcpip` and `forward_global` |

`keepalive`, `key_exchanges`, `wait_on` and `disconnect_on` complete the connection operations.

| Server function | Description |
| --- | --- |
| `accept_on` | Accepts connections from a listener and calls a handler for each one. The handler gets a function to call once the connection has authenticated. `accept_on` closes connections according to `ServerConfig.startups` (OpenSSH's `MaxStartups`). |
| `serve_from` | Serves one connection over a stream, with the local and remote addresses you pass. The `ConnectionHandle` and `connection_of(incoming)` give those addresses to the handlers. |
| `check_signature` | Checks a `KeySignature`, which is the signature of a public key login over the session identifier. It is the default of `ServerAuth.signed_key`, so a server can let another process decide. |

`ServerConfig.login_grace` closes a connection that has not authenticated within that many seconds.

The `*ConnectionHandle` is the thread-safe, copyable view of a live connection. `spawn` accepts it but refuses the droppable `Connection`. `open_session_on`, `direct_tcpip_on` and `keepalive_on` run on it from any green thread. So a program can run its own accept loop and open one `direct-tcpip` channel for each client.

Global requests take turns on the connection. The connection matches each channel open to its reply by channel number. Once the connection ends, `open_session_on`, `direct_tcpip_on` and `keepalive_on` fail instead of hanging.

## std/ssh/wire

`std/ssh/wire` reads and writes the SSH wire data types. It has these parts:

- a `Reader` with `reader`, `read_u8`, `read_bool`, `read_u32`, `read_u64`, `read_string`, `read_str`, `read_mpint`, `read_names`, `read_bytes`, `left`, `offset`, `rest` and `finish`
- the `put_*` writers: `put_u32`, `put_u64`, `put_bool`, `put_string`, `put_str`, `put_mpint` and `put_names`
- `has_name`

The `Reader` fails with `Malformed` on short, negative or non-minimal input.

## std/ssh/key

`std/ssh/key` has these parts:

- Public key lines (`parse_line`, `format_line`, `fingerprint`)
- `authorized_keys` with options (`parse_authorized_keys`, `find_authorized`, `authorized_option`)
- `known_hosts` with hashed names, `@cert-authority` and `@revoked` (`parse_known_hosts`, `check_host_key`, `known_hosts_verifier`, `trust_on_first_use`)
- `openssh-key-v1` private keys with `aes256-ctr` and bcrypt KDF encryption and PEM keys through `std/crypto/x509` (`load_private_key`, `parse_private_key`)
- `Signer`, `sign`, `verify`
- certificates (`parse_certificate`, `certificate_signed_by`, `check_certificate`, `certified_signer`)

## std/ssh/agent

`std/ssh/agent` is an ssh-agent client. It has these functions:

- `connect`
- `connect_env`, which uses `SSH_AUTH_SOCK`, and on Windows `\\.\pipe\openssh-ssh-agent` when it is unset
- `connect_pageant`, which connects to Pageant through its window, on Windows
- `connect_any`, which tries `SSH_AUTH_SOCK`, then on Windows the OpenSSH pipe and Pageant
- `identities`
- `sign`
- `signers`, which returns the `key.Signer`s that `AuthMethod.PublicKey` takes

## std/ssh/sftp

`connect` over a stream and `open` over an SSH connection return a droppable `Client`. Its `handle` is the `*Session` that every operation takes.

The operations are:

- `stat`
- `lstat`
- `set_attrs`
- `remove`
- `mkdir`
- `rmdir`
- `real_path`
- `rename`
- `read_link`
- `symlink`
- `list`
- `open_dir`
- `read_dir`
- `read_file`
- `write_file`

The OpenSSH extensions are:

- `posix_rename`
- `hardlink`
- `statvfs`
- `limits`

`open_file` returns a droppable `File`. A `File` has these operations:

- `read`
- `read_at`
- `write`
- `write_at`
- `seek`
- `fstat`
- `set_file_attrs`
- `sync`
- `flush`
- `close`
- `stream`, which gives an `io.Stream`

| Function | Description |
| --- | --- |
| `serve` | Runs the server over a stream. |
| `handler` | Returns the channel handler that serves the `sftp` subsystem for `ssh.ServerConfig`. |
| `serve_from` | Runs the server over a stream. It resolves relative paths from a start directory inside the root, such as a login's home directory. |

All three are confined to a root directory.

## std/ssh/login

`handler(Config)` returns the channel handler that serves `session` channels as `sshd` does. It handles these requests:

- `pty-req`
- `env`
- `shell`
- `exec`
- `subsystem sftp`
- `window-change`
- `signal`

`Config` holds these settings:

- how to find an `Account` (`system_account` reads `/etc/passwd` and `/etc/group`)
- which variables `accept_env` admits, as patterns
- whether terminals are offered
- the `PATH`
- the `sftp` command
- the `Launcher`

| Function | Description |
| --- | --- |
| `prepare` | Turns a `Request` into the `Launch` of the account's login shell, `shell -c` or the sftp command, or into `none`. A `Request` holds a `Program` of `Shell`, `Command` or `Subsystem`, the variables and the terminal. |
| `local` | The `Launcher` that works in this process. It opens terminals with `open_terminal_for` and starts each `Launch` with `start_launch`. It runs as the account when the account differs from the process's user. |
| `records` | Writes each terminal session's start and end to a utmp and a wtmp file. |

A session on a terminal leads a new session. The terminal is the controlling terminal of that new session. Without a terminal, its streams are pipes, and standard error is the channel's extended data. The server answers the `shell`, `exec` or `subsystem` request before it sends any of the child's output. The channel gets `exit-status` or `exit-signal` when the child ends. If the channel closes first, the server hangs up the child's process group.

## std/mdns

The codec has these functions:

- `query`, which makes a one-shot query
- `answer`, which reads the address a response gives for a name
- `respond`, which answers a query for a list of `Host`s as a `Reply` to the querier or the group
- `group`, `port`, `is_local` and `random_name` (a version 4 UUID under `.local`)

`resolve` sends the queries from port 5353 and waits for an address. `responder` returns a droppable `Responder`. The `Responder` answers for the names that `publish` gives to its `Handle`.

## std/stun

`std/stun` implements STUN. The message codec has these parts:

- `Message` (class, method, 12-byte transaction, attributes)
- `message`, `add`, `find`, `encode` and `parse`
- `looks_like`, the RFC 7983 test that separates STUN from DTLS and RTP

These functions protect and check messages and use sockets:

| Function | Description |
| --- | --- |
| `seal` | Appends MESSAGE-INTEGRITY (HMAC-SHA1), MESSAGE-INTEGRITY-SHA256 and FINGERPRINT, as a `Protection` says. |
| `check_integrity` and `check_fingerprint` | Verify a parsed message. |
| `client` | Binds a UDP socket and a reader, and returns a `Client` that closes its socket when dropped. |
| `request` | Sends a message with the retransmission schedule of `waits` and returns the matching response. |
| `binding_address` | Asks a server which address it sees. |
| `respond` | Answers one datagram for a Binding server, with short-term credentials. |
| `serve` | Runs `respond` on a socket. |

The typed attribute functions are:

- `add_address`, `add_xor_address`, `get_address` and `get_xor_address`
- `reflexive_address`
- `add_text` and `get_text`
- `add_u32` and `get_u32`
- `add_u64` and `get_u64`
- `add_error_code` and `error_code`
- `add_unknown_attributes` and `unknown_required`

The module also has a constant for every method and every attribute that ICE and TURN use.

`long_term_key` (MD5) and `long_term_key_sha256` make long-term keys.

## std/ice

`std/ice` models candidates with these names:

- `Candidate` and `Kind`
- `priority`, `pair_priority`, `foundation` and `local_preference`
- `format` and `parse`, for the SDP `candidate` attribute

`agent` makes an `*Agent` from a `Config`.

- The caller gives it received datagrams with `receive` and the time with `tick`.
- The caller drains `poll_transmit` and `poll_event`, and `next_timeout` says when `tick` is next due.

| Function | Description |
| --- | --- |
| `gather`, `set_remote_credentials`, `add_remote_candidate`, `end_of_remote_candidates`, `set_remote_lite`, `restart`, `selected`, `note_sent` and `close` | Drive it. |
| `receive_relay` and `relay_lost` | Carry the messages and the end of a TCP or TLS connection to a TURN server. |
| `local_addresses` | Lists the host's interface addresses. |

## std/turn

| Function | Description |
| --- | --- |
| `client` | Makes a `*Client` from a `Config` (the server, the `Transport` and TLS server name, the long-term username and password, the lifetime asked for and the retransmission schedule). |
| `start` | Sends the Allocate. |
| `receive` | Takes each message from the server and returns the `Payload` a peer sent. |
| `send_to` | Relays data to a peer. |
| `tick`, `next_timeout`, `poll_transmit`, `poll_event` (an `Event` when the allocation succeeds or fails) and `close` | Drive it. |
| `connection_lost` | Ends an allocation whose connection closed. |
| `Client.state` and `Client.relayed` | Report the allocation. |
| `ChannelData`, `is_channel_data`, `encode_channel_data` and `parse_channel_data` | Frame channel data. |
| `Framer`, `framer`, `feed` and `partial` | Split a TCP or TLS stream into messages. |
| `parse_uri` | Reads a `turn:` or `turns:` URI into a `Uri`. |

## std/ice/session

`Options.tls` and `Options.connect_timeout` set up the connections to TCP and TLS TURN servers.

`Session` is the droppable owner and `Handle` is its copyable view. These functions take a `Handle`:

- `credentials`, `gather` and `candidates`
- `set_remote_credentials`, `add_remote_candidate`, `end_of_remote_candidates` and `set_remote_lite`
- `restart`, `send`, `selected`, `state` and `close_session`

`Handle.events` carries the agent's events. `Handle.incoming` carries the datagrams that are not STUN.

## std/dtls

`Config` names:

- the role
- the `Identity`
- the peer `Fingerprint`s to accept (or `unverified`)
- the cipher suites, groups and `use_srtp` profiles
- the versions from `min_version` to `max_version` (`dtls12` and `dtls13`)

`conn` makes a `*Conn`.

- The caller gives it received datagrams with `receive` and the time with `tick`.
- The caller drains `poll_transmit`, `poll_event` and `read`, and `next_timeout` says when `tick` is next due.

| Function | Description |
| --- | --- |
| `start` | Sends the first ClientHello. |
| `write` | Sends one application message. |
| `close` | Sends `close_notify`. |
| `update_keys` | Sends a DTLS 1.3 KeyUpdate. |
| `state`, `version`, `peer_certificate`, `cipher_suite` and `srtp_profile` | Report the connection. |
| `export_keying_material` and `export_keying_material_context` | Return the keying material of RFC 5705 or, over DTLS 1.3, of RFC 8446 section 7.5. |
| `generate_identity` | Makes a self-signed ECDSA P-256 certificate. |
| `fingerprint`, `format_fingerprint`, `parse_fingerprint` and `fingerprint_matches` | Handle the SDP `a=fingerprint` digests. |

## std/dtls/session

`open` returns a droppable `Session`. The `Session` sends `close_notify` when released. `Handle` is its copyable view.

These functions take a `Handle`:

- `wait_connected`
- `send`
- `receive`
- `update_keys`
- `export_keying_material`
- `describe_session`
- `close_session`

`describe_session` returns an `Info` that includes the version. `Handle.data` carries the application messages. `Handle.events` carries the connection's events.

## std/rtp

`parse` and `marshal` read and write a `Packet` with its contributing sources, padding and header `Extension`s in the one-byte or two-byte form of RFC 8285.

| Function | What it does |
| --- | --- |
| `header_length`, `ssrc_of`, `sequence_of` | Read a header without parsing the rest. |
| `find_extension` | Looks an element up. |
| `sequence_after` | Compares sequence numbers across the wrap. |
| `parse_rtcp`, `marshal_rtcp` | Read and write a compound packet as `Rtcp` values: `SenderReport`, `ReceiverReport` with `ReportBlock`s, `SourceDescription`, `Goodbye`, `GenericNack`, `PictureLoss`, any other feedback as `FeedbackMessage` and any other type as `RawPacket`. |
| `classify` | Names what a datagram on a shared WebRTC socket is (RFC 7983). |

## std/srtp

`context` keys a `*Context` for one direction from a master key and salt. `from_dtls` turns the `EXTRACTOR-dtls_srtp` keying material of a DTLS handshake into the send and receive `Pair` of one endpoint. `keying_material_size` says how much to export. `protect` and `unprotect` handle RTP, and `protect_rtcp` and `unprotect_rtcp` handle RTCP. Every failure is an `Error`.

## std/sctp

| Name | What it does |
| --- | --- |
| `Config` | Names the role, the ports, the packet size, the receiver window and the timers. |
| `assoc` | Makes an `*Assoc`. |
| `receive` | Gives the `*Assoc` the packets the caller received. |
| `tick` | Gives the `*Assoc` the time. |
| `poll_transmit`, `poll_event`, `read` | The caller drains them. |
| `next_timeout` | Says when `tick` is next due. |
| `connect` | Sends the INIT, retransmitting it up to 8 times. |
| `send` | Queues one message on a stream with a `Delivery`. |
| `reset_stream` | Asks the peer to restart a stream's sequence numbers. |
| `shutdown`, `abort` | End the association. |
| `state`, `buffered_amount` | Report the association. |

## std/sctp/session

`open` returns a droppable `Session`. `Handle` is its copyable view. These functions take a `Handle`:

- `wait_connected`
- `send`
- `receive`
- `reset_stream`
- `buffered_amount`
- `shutdown_session`
- `close_session`

`Handle.messages` carries the messages the peer sent. `Handle.events` carries the events of the association.

## std/datachannel

`open` takes an `sctp.Config` and a `session.Transport`. The `client` field of the config is true for the DTLS client. `open` returns a droppable `Peer`. The `Handle` of the `Peer` is the argument of `wait_connected`, `open_channel`, `shutdown_peer` and `close_peer`.

`open_channel` takes `Options` and returns a `Channel`. These fields of `Options` set the channel:

- label
- protocol
- ordered
- `max_retransmits` or `max_lifetime`
- priority
- `negotiated`, with an `id`

`send_text`, `send_binary`, `receive` and `close_channel` use the `Channel`.

| Name | What it does |
| --- | --- |
| `Handle.incoming` | Carries the channels the peer opened. |
| `Channel.messages` | Carries the messages. |
| `Open`, `encode_open`, `parse_open`, `encode_ack`, `is_ack` | The DCEP codec. |

## std/sdp

`parse` reads a `Session`, which has these parts:

- `Origin`
- `Connection`s
- `Bandwidth`s
- `Timing`s
- `Media`, each with its `Attribute`s

`format` writes the `Session` with CRLF line ends. The accessors take the `Session` and the `Media`.

| Function | What it does |
| --- | --- |
| `ice_ufrag`, `ice_pwd`, `ice_options`, `fingerprints`, `setup`, `direction`, `end_of_candidates` | Read an attribute from the media, or from the session when the media has none. |
| `mid`, `candidates`, `sctp_port`, `max_message_size`, `rtpmaps`, `fmtps`, `feedbacks`, `extmaps`, `msids`, `ssrcs`, `ssrc_groups`, `rtcp_mux`, `rtcp_rsize` | Read the media alone. |
| `groups`, `bundle` | Read the session. |
| `rtpmap_attribute`, `fmtp_attribute`, `extmap_attribute`, `group_attribute`, `setup_attribute`, `direction_attribute`, `msid_attribute`, `ssrc_attribute`, `ssrc_group_attribute` | Build attributes to put in a description. |

## std/webrtc

`open` takes a `Config` and returns a droppable `Peer`. The other functions take its `Handle`.

`Handle.events` carries each `Event`. An `Event` is one of these:

- a local candidate
- the `State`
- the selected ICE pair
- a `RemoteTrack` for each track the remote sends, whose `packets` carry its RTP

`Handle.channels` carries the data channels the remote opens. `Handle.rtcp` carries its RTCP.

| Function | What it does |
| --- | --- |
| `add_track` | Adds a local `Track` of a `Kind` with its `Codec`s. `opus` and `vp8` give the defaults that browsers use. |
| `create_offer`, `create_answer`, `apply_answer` | Exchange `sdp.Session`s. They run again each time the peers renegotiate. |
| `rollback` | Is for crossed offers. |
| `signaling` | Is for the `Signaling` state. |
| `restart_ice` | Is for an ICE restart. |
| `add_remote_candidate`, `end_of_remote_candidates` | Take trickled candidates. |
| `transceivers` | Lists the media sections as `Transceiver`s. |
| `set_direction`, `stop_section` | Change a media section by its `mid`. |
| `remove_track` | Stops a track sending. |
| `wait_connected`, `create_data_channel`, `codecs`, `send_rtp`, `send_rtcp`, `close_peer` | Complete the module. |

`Error` says why a description was refused.

## std/pipe

A `Pipe` owns a `Reader` and a `Writer`. Dropping either one completes it. Green threads use the copyable `ReaderHandle` and `WriterHandle` views (`adopt_reader`, `adopt_writer` and the `_on` operations). The module also has these parts:

- segmented buffers
- backpressure
- `Sequence` and `SequenceReader`
- adapters between pipes and streams

## std/cancel

`on_cancel` returns a droppable `Registration` that releases its callback. `release`, `on_cancel_handle` and `release_on` work on the copyable `RegistrationHandle`. `pause` is a sleep that ends early on cancellation.

## std/header

`std/header` has these parts:

- `Header`
- `get`, `values`, `has`, `add`, `set` and `remove`
- `token`, `token_byte`, `valid_value`, `valid` and `quote`
- `parse_value` and `param`, which resolve RFC 2231 and 5987 parameters

## std/http

### HTTP request fields

| Field | What it is |
| --- | --- |
| `Request.token` | The server cancels it when the client goes away and when the handler returns. |
| `Request.remote` | The client's IP address for connections served by `serve`, `serve_tls` and `serve_conn`. |

### HTTP serving

These functions serve HTTP: `serve`, `serve_tls`, `serve_conn` and `serve_stream`. `serve_quic` serves HTTP/3 over a `std/quic` listener.

- The `_on` forms take the listener's or connection's view: `serve_on`, `serve_tls_on`, `serve_conn_on` and `serve_quic_on`.
- The `_with` forms take that view and a `Limits`: `serve_with`, `serve_tls_with`, `serve_conn_with`, `serve_stream_with` and `serve_quic_with`.

`serve`, `serve_tls` and `serve_quic` close a connection that is slow to send a request, slow to read a response or idle. They also bound the request bodies and the connections they hold at once.

At the connection limit, a new connection makes another connection give way. The server picks the connection to close in this order:

- a connection that only sends a finished response, the slowest first
- a connection that only sends a `stream`
- a connection taken over through `upgrade`
- a connection whose handler is past `handler_timeout`

A connection with a handler running inside `handler_timeout` never gives way. `serve` and `serve_tls` keep accepting when the process runs out of descriptors.

`Limits` holds each bound as a field with a default, for example `http.serve_with(l.handle, http.Limits { max_body: 1 << 20 }, handler)`. `serve_conn` and `serve_stream` set no time limit. See HTTP server limits in the design reference.

### HTTP client

The client is pooled. `client()` and the `with_*` builders configure it. Per-request builders, `send`, `stream_to` and `download` make requests.

| Builder | What it does |
| --- | --- |
| `with_version(Http3)` | Sends `https` requests over QUIC. |
| `with_interface` | Binds every connection to a network interface. |
| `with_resolver` | Replaces `net.lookup` for host names. TLS still uses the host name for SNI and certificate checks. |
| `with_cancel` | Makes a request fail with `Io(Aborted)` once its token is cancelled. |

### HTTP URLs

The URL functions `parse_url`, `resolve` and `with_query_pair` build on `std/uri`.

### HTTP connections

`connect` returns a droppable `Connection` that closes its stream when released. `detach` returns the stream and stops the `Connection` from closing it.

### HTTP proxies

These functions send requests through a proxy:

- `with_proxy`
- `with_http_proxy`
- `with_https_proxy`
- `with_no_proxy`
- `with_proxy_from_environment`
- `with_dialer`

These proxy types work:

- an `http://` proxy, with absolute-form for `http` targets and `CONNECT` for `https` targets
- a `socks5://`, `socks5h://`, `socks4://` or `socks4a://` proxy

`no_proxy` follows Go's matching rules.

### HTTP content coding

The one content-coding table gives each coding its encoder and decoder. `accepts_coding`, `negotiate_coding` and `encode_body` read it. The client's decompression and `std/web` compression and static files share it.

### HTTP cookies

`Cookie` is the one cookie model. The jar stores it, `request_cookies` reads the `cookie` headers into it, and `set_cookie` and `format_set_cookie` write it. `std/web` sessions use it.

### HTTP cookie jar

`CookieJar` is a shared RFC 6265 jar. Its functions are:

- `cookie_jar`
- `cookie_jar_on`, for a jar that reads a `clock.Clock`
- `with_cookie_jar`
- `jar_set`
- `jar_header`
- `jar_cookies`
- `jar_clear`

The jar does this:

- It enforces the `Secure` rules and the `__Secure-` and `__Host-` prefixes.
- It rejects a `Domain` that is a public suffix other than the request host.
- It converts a `Domain` and a URL host with non-ASCII characters to their `xn--` form.

### HTTP streamed responses

The server writes a `Response` whose `stream` is a `chan[u8[]]` as the handler produces it, until the handler closes the channel. It writes the body chunked on HTTP/1.1 and as DATA frames on HTTP/2. Its `finish` function, when set, returns the trailer fields that the server sends after the last chunk.

### HTTP duplex serving

`serve_duplex_conn_on` and `serve_duplex_tls_conn_on` serve one HTTP/2 connection whose handlers receive `Request.upload` while they answer. They stop accepting streams with a `GOAWAY` when the drain channel closes. `serve_duplex_conn_with` and `serve_duplex_tls_conn_with` take a `Limits`, which `grpc.ServerOptions.limits` passes to them. `receive_body` and `receive_body_until` read an `Upload`. `admission` makes the shared limits that `serve_duplex_conn_in` and `serve_duplex_tls_conn_in` serve under. A `grpc.Server` uses it to cap its connections.

### HTTP calls

`open_call`, `call_send`, `call_receive` and `call_close` run one HTTP/2 exchange over the client's connection. The caller sends the request body as it produces it. The caller reads the response as `CallEvent`s.

## std/http/websocket

`std/http/websocket` has these operations:

- `receive`, `send_text`, `send_binary`, `ping` and `close`
- an `_on` form of each, which works on a `*SocketHandle`
- `adopt` and `detach`, which also work on a `*SocketHandle`

`accept` and `dial` return a droppable `Socket`. A `Socket` sends a normal close when released. `accept` sends the `101` through `http.upgrade`. `dial` works over `ws` and `wss`.

## std/http/sse

`std/http/sse` has three groups of names.

- shared: `Event` (`id`, `event`, `data`, `retry`), `format`, `comment` and `keepalive`
- server: `stream`, `stream_with`, `serve_events`, `serve_events_with`, `Emitter` and `last_event_id`
- client: `parser`, `feed`, `parse` and `listen`

The client reads a `text/event-stream` response with any chunking and with CR, LF or CRLF line ends.

## std/http/files

The content type comes from the extension, then from sniffing. A weak `ETag` and `Last-Modified` work with `If-None-Match` and `If-Modified-Since`. The module answers a single `Range` as 206 or 416, with `If-Range`. It supports `HEAD`, and it streams the body.

## std/http/hpack

HPACK (RFC 7541) header blocks for HTTP/2, with no I/O.

`decoder(limit)` starts a decoder whose dynamic table holds at most `limit` bytes. `decode` takes a complete header block and returns its fields. It fails `Malformed` on hostile input and `TooLarge` when the fields measure more than 1 MiB. After any failure the caller must close the connection, because the table can differ from the peer's.

`encode` writes a header block with the static table only, so an `Encoder` keeps no state between blocks.

`table_size` and `table_entries` expose the dynamic table.

## std/http/huffman

`decode` fails `Malformed` on the EOS symbol. It also fails `Malformed` on padding that is longer than 7 bits or not all ones. It never panics on any input.

## std/http/qpack

`Decoder` keeps the dynamic table. `decoder` takes the maximum table capacity, the blocked stream limit and the field section size limit. These functions work on a decoder:

| Function | What it does |
| --- | --- |
| `on_encoder_stream` | Consumes encoder stream bytes split at any point, buffers at most 64 KiB of an incomplete instruction and returns the blocked streams that can now decode. |
| `decode` | Returns `Decoded`, which is either `Fields` or `Blocked`, and queues a Section Acknowledgment. |
| `cancel_stream` | Queues a Stream Cancellation. |
| `take_decoder_stream` | Returns the queued decoder stream bytes plus one Insert Count Increment. |

`Encoder` writes field sections with the static table only. So they never block, and nothing goes on the encoder stream. `on_decoder_stream` accepts Stream Cancellations and fails `Malformed` on any other instruction.

`decompression_failed`, `encoder_stream_error` and `decoder_stream_error` are the HTTP/3 codes `0x200`, `0x201` and `0x202`. They stand for failures of `decode`, `on_encoder_stream` and `on_decoder_stream`.

Every entry point fails `Malformed` on hostile input. It caps integers at 2^62-1. It checks these values before it uses them:

- strings
- indexes
- Required Insert Counts
- Bases
- entry sizes
- capacities

`static_table`, `insert_count`, `table_size` and `table_entries` expose the tables.

## std/web

`std/web` is a router with groups, middleware and typed JSON endpoints. It also has these parts:

- problem details (RFC 9457)
- an OpenAPI 3.1 document built from the types
- cookie sessions
- CSRF protection
- API key, Basic and bearer authentication
- CORS
- response compression

`static` and `static_with` serve a directory. On Windows they answer `404` for a stream (`a.txt::$DATA`) or an 8.3 short name, because either could name a hidden file. `events` and `event_stream` serve server-sent events.

`openapi` registers a route like any other, so it carries the middleware of the app or group it is registered on. Register it on a protected group to protect the document.

A visitor who has never held a value in `Session.values` adds no session entry to the `SessionStore`. This holds for every route the visitor reaches. What `csrf_token` and `oidc_login` keep does not count. If the application sets its own session values for visitors who are not signed in, put `session_clear` behind `require_session`. Then only a signed-in visitor adds a day-long entry.

A sign-in callback adds an entry that leaves after `OidcClient.max_login_age`. The store counts these entries apart from sessions. A full table moves into a filter and signs nobody out. Signing every session out takes about 17.8 million live entries. That is 206 sign-outs a second for a day.

While a table's filters are live, a false match signs out up to about 0.7% of the sessions issued before them. A `SessionStore` the application supplies has neither bound. `file_session_store` keeps revocations across a restart.

## std/tls

`client`, `server` and `dial` return a droppable `Session`. When released, it sends `close_notify` and closes the stream beneath it. Its `handle` is the shared `*SessionHandle`, which holds these fields:

- `protocol`
- `version`
- `group`
- `suite`
- `cipher_suite`
- `peer_certificates`

`client_handle` and `server_handle` return the view alone. `client_for` is `client_handle` with `server_name` defaulting to a host through `for_host`. `read_on`, `write_on`, `close_on` and `stream_on` operate on the view.

`quic_client` and `quic_server` run the TLS 1.3 handshake of RFC 9001 and return a `QuicResult`. They work through a `QuicTransport` of callbacks. The callbacks send and receive handshake bytes per `Level` and install each `QuicSecret`. `suite_hash`, `key_size`, `cipher` and `expand_label` derive keys for a `Suite`.

| Field | What it holds |
| --- | --- |
| `Config.staples` | The OCSP responses a server staples. |
| `Config.revocation` | The revocation check of a client. See Certificate status. |
| `Config.credentials` | A `CredentialSource`. Its `choose` takes a `HelloInfo` (server name and offered protocols). It returns the `Credentials` (chain, key, staples and the protocol to select) of one handshake. |

| Part | Public as |
| --- | --- |
| TLS 1.2 key schedule, public for `std/dtls` | `suite12_of`, `prf`, `extended_master_secret`, `verify_data`, `key_block12` and its `KeyBlock12`. |
| Key exchange, public for `std/dtls` too | `Share`, `ephemeral_share` and `shared_secret`. |
| TLS 1.3 key schedule, public for `std/dtls` as well, with the label prefix as a parameter | `suite13_of`, `expand_label_with`, `key_schedule` and its `KeySchedule`, `derive_secret`, `finished_mac` and `export_secret`. |

`retry_random`, `message_hash`, `verify_content` and `downgrade_sentinel` serve the handshake.

## std/serde

Readers share `parse_integer`, `parse_unsigned` and `syntax_at`. `syntax_at` builds the `Syntax` error for a line and column. The helpers that the derived code calls are private.

`Tree`, `Node` and `Member` are the value shape that these share:

- CBOR
- MessagePack
- TOML
- YAML
- template data

`to_tree` builds a `Tree` from any value. `tree_reader` reads a `T` from a `Tree`.

`key_text` and `unsigned_tree` hold the key text and the `u64` range rule.

A format maps its own value type `V` to a tree with `node_of` and a `Shape[V]` function. It maps a tree back with `value_of` and a `Rebuild[V]`.

## std/json

`std/json` reads and writes JSON as UTF-8 bytes. It has these parts:

- a reader and a writer
- the `Value` document model
- member builders: `text_member`, `int_member`, `bool_member`, `base64url_member`, `object_member` and `array_member`
- typed getters: `field`, `field_text`, `field_int`, `text_of` and `int_of`
- `equal`, which compares numbers by value and ignores the order of object members
- `serialize[T]` and `deserialize[T]`, with naming policies

## std/json/pointer

Edits return a new document.

## std/json/schema

`compile` and `compile_with` check the schema. They resolve `$ref`, `$anchor`, `$dynamicRef` and registered resources, and they precompile patterns. `validate` returns `Violation`s. Each one has the instance pointer, the keyword pointer and a message.

`unevaluatedProperties` and `unevaluatedItems` use annotations from the branches that passed. `format` annotates or asserts.

## std/sql

### SQL connection handle

`ConnectionHandle` is the copyable view of closures that `std/orm` and `std/sql/pool` use. The owner holds it in its public `handle` field. `adopt` makes an owner from one. The other types are `Value`, `Rows`, `Error`, `Options` and `Dialect`.

### Query text

A value goes into a query as a parameter. The compiler rejects a `str` that is not constant inside the text of a query with `built-query`. `sql.trusted(part)` accepts a part the program chose, such as a column name matched against a list.

### SQL streaming and cancellation

Besides `query`, `each` and `execute`, a handle has `stream`. It passes each result set of a call in order as `Event`s:

- `Columns`
- one `Row` per row
- `Done` with its count

The count is `none` when the server reported none and `some(0)` when it reported zero.

| Operation | What it does |
| --- | --- |
| `cancel` | Another green thread calls it to stop the running call with `Cancelled` and leave the connection usable. |
| `on_notice` | Sets the function that receives the connection's `Notice`s. The notices are every message the server sends as a `Diagnostic`, every PostgreSQL notification, and a `Setting` whenever the server changes a session setting. |

### SQL result sets and columns

`query_all` returns every result set of a call with its count. That count, `Rows.count` and the result of `execute` are 0 when the server reported none.

A `Column` carries `precision`, `scale` and `length`.

- `scale` is also the fractional-second digits of a time type.
- `length` is -1 when unbounded.

Each of the three is 0 when the server states none.

A `Column` carries `table` and `number`. They are the OID of the table the column comes from and its attribute number there. Only PostgreSQL reports them.

### SQL describe and prepared statements

| Function | What it does |
| --- | --- |
| `describe` | Parses a statement and returns its columns and parameter type names as a `Description` without running it. |
| `stream_prepared` | Runs exactly one statement as a prepared statement and reports events as `stream` does. So text holding a second statement fails, even without parameters. |

Both fail with `Unsupported` on a handle that does not set them. Every driver but PostgreSQL leaves them unset.

### SQL server text and errors

| Name | What it does |
| --- | --- |
| `Options.server_text` | Asks PostgreSQL and SQL Server for the server's exact text, as `Text`, in place of decoded values. |
| `Error.Server` | Holds every error of the call in order as `Diagnostic`s, each with a `Level`, a code, a message and the fields its protocol carries. |

`server_error` builds one from a code and a message.

### SQL dialects

A `Dialect` is a record. It owns everything that differs between databases:

- the OpenTelemetry system name
- default port
- placeholder prefix
- identifier quotes
- generated-key and paging syntax
- column types
- the conditional `CREATE TABLE`
- the session lock statements
- the write-transaction statement

`postgres()`, `sqlserver()`, `sqlite()`, `mysql()` and `mariadb()` build the five dialects. The `numbered_placeholders` flag, the `LastInsertId` key return, the `LimitUnbounded` paging and the `Upsert` clause cover what MySQL does differently. `upsert_clause` writes `ON CONFLICT` or `ON DUPLICATE KEY UPDATE`. `std/orm` and `std/sql/migrate` read the one a connection carries.

### SQL transaction rollback

`rolled_back` rolls a transaction back after an error and reports the rollback's own error when it fails.

## std/sql/driver

A `Session` holds the busy, cancelled and closed state and the notice function. Every operation of a connection runs as a call on the session. A call fails with `Busy` or `Closed`. It abandons the connection on an error the driver calls fatal. `establish` runs the login under it.

| Function | What it does |
| --- | --- |
| `collect` | Buffers a call's events into its last result set. |
| `rows` | Turns an `each` visitor into an event callback. |
| `ignore_event` | Discards events. |
| `report`, `setting`, `listener` | `report` passes a diagnostic to the notice function. `setting` passes a session setting to it. `listener` makes the `on_notice` that replaces it. |
| `dial` | Opens the socket at the dialect's default port. |
| `traced` | Wraps a handle with `otel.instrument_sql`. |
| `fatal`, `abandon`, `terminate` | `fatal` says whether an error leaves the connection unusable. `abandon` closes the session and stream after a failed read or write. `terminate` closes them after the driver's goodbye. |
| `call` | Runs an operation that is not part of the handle, such as a ping, as a call on the session. |
| `connection` | Guards, traces and adopts a driver's handle. It passes `cancel` to the driver only while a call runs, and once per call. So `std/sql/postgres`, `std/sql/sqlserver`, `std/sql/mysql` and `std/sql/sqlite` do not import `std/otel`. |

## std/sql/mysql

The module has these parts:

- `connect`, `connect_tls`, `connect_with` and `connect_stream`
- a `State` that tracks the server, thread id, schema and transaction
- `begin_with` for an isolation level
- `savepoint`, `rollback_to` and `release`

## std/sql/sqlite

| Function | What it does |
| --- | --- |
| `open`, `open_with` | Open a database. `open_with` takes the read-only, create and busy timeout settings. |
| `exec` | Runs scripts. |
| `query`, `each`, `stream`, `execute` | Take `?` or `?N` parameters and use cached prepared statements. |
| `cancel` | Interrupts the running statements through `sqlite3_interrupt` from any green thread. Each statement fails with `sql.Error.Cancelled`. |
| `close`, `close_on` | Closing a closed database has no effect. |
| `connection` | Presents a database as an `sql.Connection`. The one `connection` returns leaves closing to the `Database`. |
| `connect` | Presents a database as an `sql.Connection`. The one `connect` returns closes it. |

The module also has these functions:

- `last_insert_id`
- `begin`
- `begin_immediate`
- `commit`
- `rollback`

`backup` copies a database to a file through the online backup API.

A closed `Database` fails with `sql.Error.Closed`. Calls block their OS thread.

## std/sql/pool

`open` takes a `Config` with these fields:

- `max`
- `max_idle`
- `idle_timeout`
- `max_lifetime`
- `wait_timeout`
- `ping_after`
- `ping`
- `clock`

`acquire` and `acquire_until` (with a cancel token) park in first-in first-out order while every connection is in use. A droppable `Lease` returns its connection on release. It also discards the notice function set through it. A call that fails with `Cancelled` leaves the connection in the pool.

The module also has these functions:

- `with`
- `discard`
- `prune`
- `stats`
- `shutdown`

## std/sql/migrate

The migration functions are:

- `plan`
- `with_table`
- `status`
- `up`
- `up_to`
- `down`

`from_text` and `load_dir` read `-- +up` and `-- +down` files named `NNN_name.sql`.

## std/dbus

`std/dbus` has these parts:

- the `Value` enum and `Type` signatures, with `encode`, `decode`, `encode_message` and `decode_message`
- addresses
- SASL authentication
- the session and system buses
- method calls
- signals
- match rules
- name ownership
- properties
- introspection
- exported objects

See `### D-Bus`.

## std/portal

See `### Desktop portals`.

## std/atspi

See `### Accessibility`.

## std/com

See `### COM`.

## std/office/word

See `### COM`.

## std/office/docx

See `### Word documents`.

## std/compress/bzip2

The decoder reads multiple streams and blocks and checks both CRCs. Randomised blocks fail with `Unsupported`.

## std/compress/misa77

misa77 suits data written once and read many times: compression is slow and decoding is fast. Light and heavy streams decode with no entropy stage, about two and a half times as fast as entropy streams.

| Level | Format | Use |
| --- | --- | --- |
| 1 and 2 | Light | The fastest compression. |
| 3 | Light | The default. |
| 4 and 5 | Light | Smaller light streams, compressed more slowly. |
| 6 | Heavy | The smallest stream without entropy coding. |
| 11 to 13 | Entropy | The smallest streams. |

`decompress` takes exactly one stream. A light token whose match runs past 32 bytes is `Malformed`, as the format requires. The reference decoder accepts one and copies only 32 of its bytes. Every other stream decodes the same in both, or fails in both.

## std/compress/codec

This module holds the parts that the compressors share:

- a growable `Buffer` that packs bits
- a `BitReader`
- two-level Huffman decode `Tables`
- a length-limited Huffman `Builder`
- hash-chain `Chain` and `walk`
- a shared LZ77 `History` window (`history`, `append`, `index_to`, `extend_back`)
- the one-shot `decompress` scaffold with `output_for`, `deliver` and `each_chunk`
- the streaming `Encoder` shell (`encoder`, `encode`, `flush`, `finish`)
- `copy_match`
- LEB128 varints

## std/hash

`std/hash` also has these:

- FNV-1 and FNV-1a in 32 and 64 bits
- SipHash-2-4 and SipHash-1-3 with a 16-byte key, in 64-bit and 128-bit forms
- MurmurHash3: `murmur3_32` and `murmur3_128`
- wyhash final 4.2
- `jump` consistent hashing
- `rendezvous` hashing

## std/bits

The module has word operations and dense bitsets. The word operations are:

- `popcount`
- `trailing_zeros`, which uses the processor bit scan
- `leading_zeros`
- `bit_length`
- `select_in_word`
- the 32 and 64-bit rotations `rotl32`, `rotr32`, `rotl64` and `rotr64`

These modules use the word operations for rotations, bit counts and bit lengths:

- `std/hash`
- `std/rand`
- `std/text`
- the JSON, XML and YAML readers
- the compressors

## std/crypto

The source is `getrandom` on Linux, `ProcessPrng` on Windows, and the host's `crypto.getRandomValues` through `low.entropy` for `browser/wasm32`. `wipe` zeroes a byte slice. A failing operating system source panics.

A refill runs 12 ChaCha20 blocks under the key with `aead.chacha20_blocks`. It replaces the key with the first 32 bytes of the first block (fast key erasure) and keeps the other 736 bytes as a buffer. A request copies its bytes out of the buffer and overwrites them with zeros. So memory after a request holds only keystream that no request has taken. It holds neither the key that produced its bytes nor the bytes handed out.

The rounds load and store every working word in the generator's own block, so the working state is never written to the stack. The refill zeroes the block's working words when it ends.

The generator replaces the key from the operating system after 1 MiB of output and in a forked child.
| Platform | Fork check |
| --- | --- |
| Linux | The generator recognises a child by a page mapped with `MADV_WIPEONFORK` (`sys.map_fork_marker`). The page's first word is 1 in the parent and 0 in the child, so a request pays one load. |
| Linux, when the page cannot be mapped | The request compares the process id. |
| Windows and `browser/wasm32` | These platforms have no `fork`, so the generator checks nothing. |

The generator state is the module's 1024-byte `__static_block`. Every green thread and OS thread shares it, and a `__lock` word in it guards it. The generator does not keep it per OS thread. A green thread moves between OS threads, so per-thread state would give no exclusion on its own.

Nothing preempts a holder of a `__lock`, and the collector does not run until the holder returns. So the generator holds the lock only across loops over the block, never across an allocation or a system call. It allocates the result, reads the operating system source and maps the marker page before or after the lock.

The generator serves requests over 4096 bytes in 4096-byte chunks. Each chunk takes the lock once.

## std/crypto/limb

The module has these functions:

- `carry` and `borrow` out of a 64-bit step
- `add`, `sub` and `add_masked` over limb slices
- `from_bytes` and `to_bytes`, which convert between big-endian bytes and limbs
- the constant-time `same`, `mask_of`, `blend`, `choose`, `gather`, `equal` and `is_zero`

`same_limbs` and `zero_limbs` compare whole slices and return `1` or `0`, for a mask. `std/crypto/nistec`, `std/crypto/rsa`, `std/crypto/edwards25519` and `std/crypto/pairing` build on this module.

## std/crypto/drbg

`std/crypto/drbg` is an AES-256 CTR_DRBG on a `*CtrDrbg`. It has these functions:

- `instantiate` (entropy, nonce, personalization), with the derivation function
- `instantiate_without_df` (exactly 48 bytes of entropy, personalization of at most 48 bytes), without the derivation function
- `reseed`
- `generate`, with additional input
- `uninstantiate`

Without the derivation function, reseed entropy is exactly 48 bytes and additional input is at most 48 bytes. The generator pads the additional input with zeros. The NIST post-quantum known-answer files come from this generator.

A request is at most 65536 bytes (2^19 bits). `generate` fails with `ReseedRequired` after 2^48 requests.

The caller supplies all entropy. The module reads no entropy source.

Every operation zeroes the copies of the entropy and additional input, the derived seeds, the intermediate keys and the AES key schedules that it makes. So a `*CtrDrbg` holds the only secrets the generator keeps.

The AES block function is the one in `std/crypto/aead`.

## std/crypto/aead

The module has these AES functions:

- the AES block functions for 128-, 192- and 256-bit keys: `aes_key`, `encrypt_block_into`, `decrypt_block` and `decrypt_block_into`
- `aes_wipe`, which zeroes a key schedule

It has these ChaCha20 functions:

- `chacha20_block`, the RFC 8439 block function
- `chacha20_state` and `chacha20_blocks`, which run the block function over a 32-word state that the caller owns
- `chacha20_xor`, which takes the RFC 8439 block counter and uses the same rounds
- `hchacha20`

The rounds of `chacha20_state` and `chacha20_blocks` load and store every working word in that state and zero it afterwards. So no word of it is held in a spilled register. `std/rand`'s `chacha` and `crypto.random` build on `chacha20_state` and `chacha20_blocks`.

## std/crypto/md5

For compatibility and checksums, not for security.

## std/crypto/cipher

`std/crypto/cipher` has AES in these modes:

- CBC, raw with `cbc_encrypt` and `cbc_decrypt`, or with PKCS#7 padding with `cbc_seal`, `cbc_open`, `pkcs7_pad` and `pkcs7_unpad`
- CTR with a 128-bit big-endian counter: `ctr`
- XTS with ciphertext stealing: `xts`, `xts_encrypt` and `xts_decrypt`

There is no ECB. CBC provides no integrity, so use an `Aead`.

## std/crypto/edwards25519

`std/crypto/edwards25519` has these parts:

- the extended `Point` with `base`, `identity`, `add`, `negate`, `double`, `multiples` and the constant-time windowed `multiply`
- the RFC 8032 point `encode` and `decode`
- the scalars modulo the group order `L`: `reduce`, `mul_add` and `canonical`

`std/crypto/ed25519` and `std/crypto/ristretto255` use this module.

## std/crypto/ristretto255

The `Element` type comes with these functions:

- `identity` and `generator`
- `decode`, which accepts canonical encodings only and returns `none` for any other
- `encode` and `equal`
- `add`, `sub` and `neg`
- the constant-time `multiply` and `multiply_base`
- `from_uniform`, the one-way map of 64 bytes

Scalars are 32 little-endian bytes below `L`. These functions work on them:

- `scalar_from_bytes` and `scalar_from_wide`
- `scalar_add`, `scalar_sub`, `scalar_mul` and `scalar_neg`
- `scalar_invert`
- `scalar_is_zero`
- `scalar_random`

## std/crypto/ecdsa

`std/crypto/ecdsa` owns these shared items:

- the curve sizes, with `scalar_size`
- the named-curve lookup, with `curve_by_oid`
- the uncompressed point encoding, with `uncompressed` and `coordinates`

`std/crypto/x509`, `std/crypto/jose` and `std/webauthn` use them.

## std/crypto/nistec

`Field` is Montgomery arithmetic modulo an odd prime of 4 or 6 limbs. It has these functions:

- `add`, `sub` and `mul`
- `to_mont` and `from_mont`
- `power` and `invert`
- `reduce_wide` and `reduce_mont`

| Function | What it does |
| --- | --- |
| `reduce_mont` | Reduces big-endian bytes of any length in a time that depends only on the length. |
| `mul` | Runs unrolled for 4 limbs. |
| `power` | Steps through 4-bit windows of its public exponent. |

`std/crypto/pairing` builds its fields on `Field`.

`Group` holds the curve, with `p256` and `p384`. It has these parts:

- the complete projective `point_add`
- `negate`
- the constant-time `scalar_mul`
- `affine`
- the uncompressed and compressed SEC1 encodings: `encode_point`, `compress` and `decompress`
- `point_at`, with its on-curve check

The scalars modulo the group order are big-endian bytes. These functions work on them:

- `order_from_bytes`
- `order_reduce`
- `order_add`, `order_sub`, `order_mul` and `order_neg`
- `order_invert`
- `order_random`

## std/crypto/hashtocurve

The forms RFC 9497 uses are `hash_to_scalar_p256`, `hash_to_ristretto255` (appendix B of RFC 9380) and `hash_to_ristretto255_scalar`.

## std/crypto/pairing

`bn254` and `bls12_381` return a `Curve`. `bn254` is alt_bn128, the Ethereum curve. A `Curve` has these parts:

- the base and scalar fields, as `nistec.Field`s
- the generators `g1` and `g2`
- the constants of the twist

Points of `G1` over `Fp` and of `G2` over `Fp2` are `Point`s in Jacobian coordinates. They have these functions:

- the complete `add`, `double` and `neg`
- `equal`, `affine` and `from_affine`
- `on_curve` and `in_subgroup`

The functions `field_add` to `field_power` work in either coordinate field.

| Function | What it does |
| --- | --- |
| `mul` | A 4-bit window that scans the whole table, for secret scalars. |
| `mul_public` | Double-and-add. |
| `msm` | Pippenger's bucket method for public scalars. |
| `msm_secret` | Reads and writes every bucket for secret ones. |

`pair` is the optimal ate pairing. It runs a Miller loop, then the final exponentiation by `(p^12 - 1)/r`.

- For BN the loop runs over the NAF of `6x + 2` with the two Frobenius lines.
- For BLS12-381 the loop runs over the bits of `abs(x)`, with a conjugation for the negative `x`. The exponentiation is by three times that exponent, which gives the values that gnark-crypto gives.

| Function | What it does |
| --- | --- |
| `check` | Multiplies several pairings with one final exponentiation. |
| `gt_one`, `gt_mul`, `gt_pow`, `gt_equal` | Work in `GT`. |

| Functions | Running time |
| --- | --- |
| `mul`, `msm_secret`, `add`, `double` and the field functions | Run in a time that does not depend on the values, except for the exponent of `field_power`. |
| `pair`, `check`, `mul_public`, `msm`, `in_subgroup` and `gt_pow` | Treat their inputs as public, so their running time depends on the inputs. |

`in_subgroup` accepts every point of BN254 `G1` on the curve, since its cofactor is 1. It tests a point of BLS12-381 `G1` with the endomorphism `(x, y) -> (beta x, y)`, which is multiplication by `-x^2` on that subgroup alone. It multiplies a point of `G2` by `r`.

## std/crypto/pasta

`fp` and `fq` return the two prime fields as `nistec.Field`s.

The `field_*` functions work on Montgomery-form limbs. They include:

- `add`, `sub`, `mul`, `square`, `neg`, `pow` and `invert`
- `sqrt`, `is_square` and `from_u64`
- `from_bytes` and `to_bytes`
- `from_uniform`, for 64 little-endian bytes that the modulus reduces
- `root_of_unity` and `delta`
- the rest

`from_bytes` accepts only the canonical 32-byte little-endian form.

`pallas` and `vesta` return a `Curve` with its `base` and `scalar` fields and `zeta`, a primitive cube root of unity of the scalar field. A `Point` is Jacobian.

These are the group operations:

- `identity` and `generator`
- `double`, `add`, `neg` and `sub`
- `equal`
- `mul` and `msm`
- `normalize` and `coordinates`
- `to_bytes` and `from_bytes`

Some of them need detail:

| Operation | What it does |
| --- | --- |
| `generator` | `(-1, 2)`. |
| `msm` | Uses interleaved width-w non-adjacent forms over tables of odd multiples for few points. Uses bucket accumulation over signed digits for many points. It chooses by an estimate of their cost, skips zero scalars and uses the points in affine form. |
| `normalize` | Points to `z = 1` with one inversion. |
| `to_bytes`, `from_bytes` | 32 bytes: `x` and the parity of `y` in the top bit, all zero for infinity. |

`hash_to_curve(c, prefix, message)` is the `pasta_curves` hash to curve. It uses `expand_message_xmd` over Blake2b-512, the simplified SWU map on the isogenous curve and the 3-isogeny.

The group operations and `field_sqrt` are not constant time. They branch on points and on scalar bits.

## std/crypto/bn254

`ec_add` and `ec_mul` pad short input with zeros and ignore the bytes after the operands.

| Function | Format |
| --- | --- |
| `decode_g1` and `encode_g1` | Read and write a `G1` point as 64 bytes, `x` then `y`. |
| `decode_g2` and `encode_g2` | Read and write a `G2` point as 128 bytes with each `Fp2` element written imaginary part first. |

All zeros is the point at infinity.

| Fails in | Error | For |
| --- | --- | --- |
| Decoding | `Coordinate` | An integer not below `p`. |
| Decoding | `NotOnCurve` | A point off the curve. |
| Decoding | `NotInSubgroup` | A `G2` point outside the subgroup of order `r`. |
| `ec_pairing` | `Length` | Input that is not a whole number of 192-byte pairs. |

`ec_mul` multiplies in constant time. Decoding and the pairing take public data.

## std/crypto/bls12381

`decode_g1` and `decode_g2` read the zkcrypto format of the IETF pairing-friendly curves draft. A compressed point takes 48 bytes in `G1` and 96 bytes in `G2`. An uncompressed point takes 96 bytes in `G1` and 192 bytes in `G2`. The compression, infinity and sort flags sit in the top three bits of the first byte. The format writes each `Fp2` element as `c1` then `c0`.

| Function | What it does |
| --- | --- |
| `decode_g1` and `decode_g2` | Fail with `Length`, `Flags`, `Coordinate`, `NotOnCurve` or `NotInSubgroup`. Their running time depends on the point. |
| `compress_g1`, `serialize_g1`, `compress_g2` and `serialize_g2` | Write the format. |
| `hasher` | Prepares the RFC 9380 suites `BLS12381G1_XMD:SHA-256_SSWU_RO_`, `BLS12381G1_XMD:SHA-256_SSWU_NU_` and their `G2` forms. |
| `hash_to_g1`, `encode_to_g1`, `hash_to_g2` and `encode_to_g2` | Use the simplified SWU map, the 11-isogeny to `E`, the 3-isogeny to `E'` and cofactor clearing by `h_eff`. Their running time depends on the length of the message, not on its bytes. |

## std/zk/groth16

A circuit is a rank-1 constraint system `<a, z> <b, z> = <c, z>` over an assignment `z`. The assignment holds the constant one, the public inputs and then the private values.

| Function | What it does |
| --- | --- |
| `Builder` (`builder`, `input`, `secret`, `term`, `scaled`, `constrain`, `product`, `system`, `assignment`, `inputs_of`) | Records a circuit. |
| `read_r1cs` | Reads a circuit from a circom `.r1cs`. |
| `read_witness` | Reads its `.wtns` witness. |
| `write_r1cs` and `write_witness` | Write the same files. |
| `setup` | Makes a `ProvingKey` and its `VerifyingKey`. It draws secrets from `crypto.random` and wipes them before it returns. |
| `prove` | Makes a `Proof` from the key, the system and an assignment. |
| `verify` | First checks that each proof point is on its curve and in the subgroup of order `r`. It checks the proof against the public inputs with one product of four pairings. |
| `proof_to_json`, `proof_from_json`, `verifying_key_to_json`, `verifying_key_from_json`, `public_to_json` and `public_from_json` | Convert between the types and the snarkjs `proof.json`, `verification_key.json` and `public.json`. |

The setup is a single party. Whoever runs it and keeps the secrets can forge proofs. So keys from `setup` suit tests and settings where the prover is the verifier. The module does not read a snarkjs `.zkey`.

`prove` and `setup` use the private values, the blinding scalars and the setup secrets only in these places:

- constant-time field arithmetic
- transforms whose access pattern follows the size of the system
- `pairing.mul` and `pairing.msm_secret`

So their running time follows the system, not those values. `verify` and the JSON and file readers handle public data. Their running time depends on that data.

## std/zk/kzg

A polynomial is its coefficients, lowest degree first. Coefficients, points and values are plain integers below `r`, least significant limb first. A commitment is `p(tau) G`, and an opening at `z` is `p(z)` with the commitment to `(p(x) - p(z)) / (x - z)`.

| Function | What it does |
| --- | --- |
| `srs_from_tau` | Makes an `Srs` of `size` powers `tau^i G` and its `Verifier`, `tau H`, from a secret `tau`. |
| `srs_from_ptau` | Reads the first `size` powers and `tau H` from a snarkjs powers of tau file. |
| `commit` and `commit_secret` | Commit to a polynomial with `pairing.msm` and `pairing.msm_secret`. |
| `open` and `open_secret` | Divide by `x - z` synthetically and commit to the quotient. |
| `verify` | Checks `e(C - y G + z proof, H) = e(proof, tau H)` with one product of two pairings. |
| `verify_batch` | Folds a list of openings with the powers of a challenge into one such product. |
| `blob_setup_from_text` | Reads the `trusted_setup.txt` of the Ethereum consensus specification and c-kzg-4844 into a `BlobSetup`. |
| `blob_to_commitment`, `compute_proof`, `compute_blob_proof`, `verify_proof`, `verify_blob_proof` and `verify_blob_proof_batch` | Are `blob_to_kzg_commitment`, `compute_kzg_proof`, `compute_blob_kzg_proof`, `verify_kzg_proof`, `verify_blob_kzg_proof` and `verify_blob_kzg_proof_batch` of EIP-4844. |

`srs_from_tau` is a single-party setup. Whoever knows `tau` can open a commitment to any value, so its setups suit tests and parties that trust one another.

`srs_from_ptau` reads the iden3 `.ptau` format, version 1. The prime in the header must be the prime of the curve. The function checks that every point lies on the curve and in the subgroup. It does not verify the contributions of the ceremony.

`blob_setup_from_text` reads 4096 `G1` points of the Lagrange basis and then the `G2` points `tau^i H`, as hex of their compressed encodings. It checks every `G1` point for the subgroup. The first `G2` point must be the generator, and the second is `tau H`.

A blob is 4096 big-endian 32-byte elements below `r`. The function evaluates its polynomial in barycentric form over the bit-reversed domain of the 4096th roots of unity generated by 7. The challenges are SHA-256 under the domain separators `FSBLOBVERIFY_V1_` and `RCKZGBATCH___V1_`.

An input that does not decode fails with `Size`, `Point` or `Scalar`. Such a failure is different from a proof that does not verify.

| Functions | Running time |
| --- | --- |
| `srs_from_tau`, `commit_secret` and `open_secret` | Depend only on the number of powers or coefficients. |
| `commit`, `open`, `verify`, `verify_batch`, the readers and the blob functions | Take their inputs as public and depend on them. |

## std/zk/goldilocks

| Functions | Work on |
| --- | --- |
| `add`, `sub`, `neg`, `mul`, `pow`, `inv`, `batch_inv` and `evaluate` | `u64` values below `modulus` |
| `ext`, `ext_add`, `ext_sub`, `ext_neg`, `ext_mul`, `ext_scale`, `ext_inv`, `ext_pow`, `ext_batch_inv`, `ext_evaluate` and `ext_evaluate_base` | `Ext` |

| Function | What it does |
| --- | --- |
| `root_of_unity(log)` | Is the root of order `2^log` that Winterfell's `get_root_of_unity` returns. |
| `twiddles(size)` | Precomputes a radix-2 transform. |
| `ntt` and `intt` | Evaluate at the powers of that root and interpolate. |
| `coset_ntt` and `coset_intt` | Do the same on `shift * w^i`. |
| `ext_ntt`, `ext_intt`, `ext_coset_ntt` and `ext_coset_intt` | Transform each coordinate of extension values. |

The arithmetic branches on its operands, so none of it is constant time.

## std/zk/stark

### STARK computations

A computation is an `Air`:

| Part | Meaning |
| --- | --- |
| `width` and `steps` | `width` columns of `steps` rows (a power of two from 4 to `2^26`) |
| `transitions` | Zero between each row and the next |
| `boundaries` | Fix cells (the public inputs, as `Boundary { column, row, value }`) |
| `periodic` | Columns that repeat with a power-of-two period |

A constraint is an `Expr`. Build one with these functions:

- `constant`
- `current`
- `next`
- `periodic`
- `add`
- `sub`
- `mul`
- `pow`

`degree` reads its degree from the tree, so no degree is declared and none can be understated.

### STARK parameters

`Params` fix `blowup`, `queries`, `grinding_bits` and `zero_knowledge`. A verifier fixes them itself and never takes them from the prover.

| Parameter | Range |
| --- | --- |
| `blowup` | 2 to 64, at least the number of composition columns the constraints need |
| `queries` | 1 to 1024 |
| `grinding_bits` | 0 to 32 |

### STARK proving and verifying

| Function | What it does |
| --- | --- |
| `prove` | Makes a `Proof` from an `Air`, `Params` and a column-major trace. It fails with `Params`, `Air`, `Trace`, `Unsatisfied` or `TooLarge`. |
| `verify` | Returns whether the proof holds and never panics on a malformed one. |

### STARK proof construction

The proof:

1. Commits the trace on the coset `7 * <w>` of size `steps * blowup`. It uses Blake3 Merkle trees. Leaf `j` holds the rows at the points `x` and `-x`.
2. Commits the composition polynomial split into columns of degree below `steps`.
3. Evaluates both at an out-of-domain point `z` and `z` times the generator of the trace domain.
4. Proves with FRI that the DEEP quotient has low degree.

FRI folds by 2. It commits layers from the second. It sends the last polynomial of at most 16 coefficients as plain values.

Queries and the combination coefficients come from a Blake3 Fiat-Shamir transcript that starts from the parameters and the exact encoding of the `Air`. So a proof does not verify under another statement. The prover finds the grinding nonce after every commitment. Each query opens the trace, the composition and every FRI layer, and the openings of one tree share their sibling hashes.

### STARK proof encoding

`write_proof` and `read_proof` turn a `Proof` into bytes. The bytes are, in order:

1. A magic
2. A header naming the parameters, the width and the number of steps
3. The roots
4. The out-of-domain values
5. The remainder
6. The nonce
7. The openings

Each number is 8 little-endian bytes below the modulus.

| `read_proof` error | When |
| --- | --- |
| `Malformed` | A proof cut short, with bytes left over or with a number at or above the modulus. |
| `Mismatch` | The header names other parameters or another shape. |

### STARK security levels

| Function | Returns |
| --- | --- |
| `security` | The level in bits as `Security`. |
| `conjectured` | `queries * log2(blowup)` plus the grinding bits once the queries alone give 80 bits, at most 191 and at most 128 for the 256-bit hashes. |
| `proven_unique` and `proven_list` | The levels of the proximity gap theorems of eprint 2024/1553 in the unique and the list decoding regimes, computed as Winterfell does. |

The proven levels are what holds without the proximity gap conjecture. The proven levels are far below the conjectured one for small parameters, so choose the `Params` from `security`, not from the conjecture alone (see `### STARK security`).

### STARK zero knowledge

With `zero_knowledge` the prover pads the trace to `steps * 2^s` rows. It uses the smallest `s` that adds at least `4 * queries + 2` rows. The added rows are random values from `crypto.random`. So each trace column takes uniformly random values at the `2 * queries + 2` points that a proof reveals. The prover also adds an extra random polynomial to the DEEP polynomial that FRI sees.

The proof hides nothing else. The openings of the composition columns are not masked. The leaves are not salted. The code makes no simulator argument. `prove` runs in a time that depends on the trace. Without `zero_knowledge` the proof is succinct and not hiding.

## std/zk/airs

`std/zk/airs` has two `Air`s, each with a trace function:

- `fibonacci` and `fibonacci_trace`: two columns, degree 1, the last value public
- `hash_chain` and `hash_chain_trace`: a Feistel chain `(l, r) -> (r + (l + k)^3, l)` with a periodic round constant column, degree 3, the output public and the input private

`round_constants` gives the 16 constants.

## std/zk/halo2

So a circuit lives in the scalar field of Vesta, which is the base field of Pallas. Its commitments are Vesta points (`std/crypto/pasta`). The proof encoding, the transcript and the verifying key hash are those of `halo2_proofs`. So a proof made here verifies there, and a proof made there verifies here.

### Halo2 parameters

| Function | What it does |
| --- | --- |
| `params(c, k)` | Derives the `2^k` generators, their Lagrange form and the points `w` and `u` by hash to curve of the domain `Halo2-Parameters`, so nobody holds a secret. |
| `write_params` and `read_params` | Use the `halo2_proofs` file layout. |
| `commit` and `commit_lagrange` | Are Pedersen vector commitments with a blinding point. |

### Halo2 constraint systems

A circuit is a `ConstraintSystem`. Make one with `constraint_system`. Add columns with `advice_column`, `fixed_column` and `instance_column`. Add selectors with `selector` and `complex_selector`.

`query_advice`, `query_fixed` and `query_instance` read a cell at a row offset. `query_selector` reads a selector. Each returns an `Expr` that these functions combine:

- `constant`
- `neg`
- `add`
- `sub`
- `mul`
- `scale`

| Function | What it does |
| --- | --- |
| `create_gate` | Adds expressions that must be zero on every usable row. |
| `lookup` | Adds an input and a table of expressions. |
| `enable_equality` | Lets a column take part in equality constraints. |
| `enable_constant` | Makes a fixed column, with equality enabled, hold the constants the regions ask for. |

### Halo2 selector rules

| Selector | Where it may appear |
| --- | --- |
| Simple selector | It may only multiply a gate. It may never take part in a sum, beside another simple selector in a product, or in a lookup. |
| Complex selector | It may appear anywhere. |

### Halo2 blinding factors

`degree`, `blinding_factors` and `minimum_rows` report the shape. The blinding factors are the largest number of queries of one advice column, at least 3, plus 2. The last `blinding_factors + 1` rows of every column are unusable.

### Halo2 assignments and layouter

An `Assignment` holds what a circuit assigns:

- the values of each fixed and advice column
- the rows where each selector is on
- the `Equal` constraints between `Cell`s, in the order the code makes them

A `Layouter` builds one as the `SimpleFloorPlanner` of `halo2_proofs` does.

| Function | What it does |
| --- | --- |
| `layouter(params, cs, instances)` | Starts it. |
| `region` | Opens a region whose cells sit at row offsets. |
| `end_region` | Places the region at the first row at which none of its columns and selectors is taken. It then puts the constants of the region in the next free rows of the first constants column. Each constant is constrained equal to its cell. |
| `constrain_instance` | Ties a cell to a public input. |
| `assign_table` | Loads a lookup table into a fixed column and fills the remaining usable rows with its first value. |
| `finish` | Returns the `Assignment`. |

These functions work on a region. Each assigned cell is an `AssignedCell` with its value:

- `assign_advice`
- `assign_fixed`
- `enable_selector`
- `copy_advice`
- `assign_advice_from_constant`
- `assign_advice_from_instance`
- `constrain_equal`
- `constrain_constant`

Regions and cells have no names. Names in `halo2_proofs` reach neither the key nor the proof.

### Halo2 key generation

`keygen(params, cs, assignment)` reads the fixed values, the selectors and the equalities. It combines the selectors into fixed columns after the fixed columns of `cs` as `halo2_proofs` 0.3.0 does.

| Selectors | Column |
| --- | --- |
| A complex selector, or one in no gate | Takes a column of its own. |
| Simple selectors that are never on in the same row | Share a column. The `k`th of them is on in the rows where the column holds `k`, while their gates stay within the degree of `cs`. |

It returns a `ProvingKey` with its `VerifyingKey`, and leaves `cs` as it was. The key follows from those inputs alone. So the prover and the verifier derive it independently, and the verifier derives it from a layout with any witness. `pinned` returns the `halo2_proofs` description of the key.

### Halo2 proving

`prove(params, pk, circuits, instances, random)` makes one proof for several circuits, as `create_proof` does. Each `Assignment` of `circuits` gives its advice columns. The entry of `instances` at the same position gives its instance columns. It takes a `random` function. Use `crypto.random`.

It runs these steps:

- the lookup permutation
- the permutation argument
- the vanishing argument
- the multi-point opening
- the inner product argument

It fails with `Instance`, `Circuit` or `Unsatisfied` when a gate, an equality or a lookup does not hold.

### Halo2 verification

`verify(params, vk, instances, proof)` checks a proof of as many circuits as `instances` has entries. It does this with one multi-scalar multiplication.

| `verify` error | When |
| --- | --- |
| `Instance` | The instance columns do not fit. |
| `Malformed` | The proof is cut short, has bytes left over, or holds a non-canonical scalar or a point that is not on the curve or is at infinity. |
| `Rejected` | The proof is well formed and wrong. |

It never panics on a malformed proof. It reads the whole proof, which `halo2_proofs` does not.

### Halo2 omissions and security

`halo2_proofs` 0.3.0 has no challenges or phases in its public API, so there are none here. This module does not provide the `V1` floor planner. See `### Halo2 security` for what is and is not protected.

## std/crypto/voprf

`std/crypto/voprf` has these parts:

- `derive_key_pair`, `generate_key_pair` and `public_key`, which make keys
- a `Client`, which calls `blind` and `finalize`
- a `Server`, which calls `blind_evaluate` and `evaluate`
- `blind_with` and `blind_evaluate_with`, which take the blind and the proof scalar, for known-answer tests
- `Error`, which names the RFC failures: `InvalidInput`, `Inverse`, `Verify`, `Deserialize` and `DeriveKeyPair`

Each batch of elements shares one DLEQ proof, which `finalize` verifies. Elements and scalars use the serialization that the suites define.

## std/crypto/rsa

`integer` strips the leading zeros that key integers from JWK and COSE have. `mod_pow` is constant-time modular exponentiation over big-endian bytes, for odd moduli of up to 8192 bits. The SSH Diffie-Hellman groups use it.

## std/crypto/blake2b

`std/crypto/blake2b` computes BLAKE2b digests. It has these parts:

- `sum`, which returns the digest of some data in one call
- an incremental `Hasher` with `hasher`, `update`, `finalize` and `clone`
- `Options`, which sets these parameters:
  - a digest size from 1 to 64 bytes
  - a key of at most 64 bytes
  - a salt of at most 16 bytes
  - a personalisation of at most 16 bytes
- `personalised`, which returns a hasher for a 64-byte digest with a personalisation

`finalize` returns the digest of the data absorbed so far. The hasher can then absorb more data, which the Halo2 transcript relies on. `hasher` and `sum` fail with `Error` (`Size`, `Key` or `Parameter`).

## std/crypto/shamir

`split` cuts a secret into `n` `Share`s, any `k` of which recover it. The x coordinates are `1..=n`, with one y byte per secret byte. The field is GF(2^8) with the AES reduction polynomial `0x11b`.

The coefficients of `split` come from `std/crypto`.

| Function | What it does |
| --- | --- |
| `split` | Fails with `BadThreshold`, `BadShareCount`, `EmptySecret` or `BadRandomness`. |
| `split_with` | Takes the `(k - 1) * secret.len` coefficient bytes as an argument. Fails with `BadThreshold`, `BadShareCount`, `EmptySecret` or `BadRandomness`. |
| `combine` | Interpolates at zero and fails with `TooFewShares`, `ZeroX`, `LengthMismatch` or `DuplicateX`. |

Field multiplication is a fixed eight-step shift and mask loop. Inversion is the fixed power `a^254`. So no table index and no branch depends on a secret byte, a coefficient or a share value. The code checks and compares only the x coordinates, which are public.

Shares have no check value. So fewer than `k` shares or a corrupted share decode to bytes unrelated to the secret, without an error.

## std/crypto/hpke

The module has two KEMs:

- DHKEM(X25519, HKDF-SHA256) (`Kem.DhkemX25519`, id 0x0020). It supports the base, PSK, auth and auth-PSK modes.
- MLKEM768-X25519 (`Kem.Mlkem768X25519`, id 0x647a), as `draft-ietf-hpke-pq-05` defines it over the X-Wing construction of `draft-irtf-cfrg-concrete-hybrid-kems-03`.

The X-Wing construction combines ML-KEM-768 and X25519 with SHA3-256. It expands a 32-byte private seed with SHAKE256. Public keys are 1216 bytes and encapsulated keys are 1120 bytes. The `DeriveKeyPair` of this KEM is the `LabeledDerive` of `draft-ietf-hpke-hpke-03`.

| KEM | Modes | An all-zero X25519 output |
| --- | --- | --- |
| `Kem.DhkemX25519` | Base, PSK, auth and auth-PSK. | Rejected with `Error.Encap` or `Error.Decap`. |
| `Kem.Mlkem768X25519` (the hybrid) | Base and PSK. The authenticated ones fail with `Error.Unsupported`. | Takes part in the combiner as zero bytes, as the draft's group definition has it. |

| Function | What it does |
| --- | --- |
| `Suite` | Pairs a `Kem` with an `AeadId`. |
| `derive_key_pair`, `generate_key_pair`, `serialize_public_key` and `deserialize_public_key` | Handle keys as `KeyPair` byte strings. |
| `Credentials` (`base`, `psk`, `auth`, `auth_psk`) | Selects the mode from which inputs are present. |
| `setup_sender`, `setup_sender_seeded` (caller-supplied ephemeral randomness, for known-answer tests) and `setup_recipient` | Return a `*Context` with `seal`, `open` and `export`. |
| `seal_single` and `open_single` | Do one message. |

A context uses the sequence number as the nonce and fails with `Error.Limit` when it is exhausted. A failed `open` does not advance it. `seal` is for sender contexts and `open` for recipient contexts. An export-only context has only `export`.

Failures are `Error` values. Pre-shared keys are not required to be 32 bytes.

## std/crypto/prehash

`Hash` is the enum of the functions that FIPS 204 and FIPS 205 accept for pre-hash signing:

- SHA-224, SHA-256, SHA-384 and SHA-512
- SHA-512/224 and SHA-512/256
- SHA3-224, SHA3-256, SHA3-384 and SHA3-512
- SHAKE128 with 32 bytes of output
- SHAKE256 with 64 bytes of output

The module also has `digest` and `oid`. `oid` is the DER object identifier that HashML-DSA and HashSLH-DSA put in the signed message.

`pure_message` and `prehashed_message` frame a message and a context string of at most 255 bytes. `pure_message` builds `0 || len(ctx) || ctx || message`. `prehashed_message` builds `1 || len(ctx) || ctx || oid || digest`.

## std/crypto/mldsa

| Function | What it does |
| --- | --- |
| `generate` and `generate_seeded` | Return `Keys`: the 32-byte seed, the public key and the expanded private key. |
| `sign`, `sign_prehash`, `sign_mu` and `sign_internal` | Take a `Randomness`. |
| `verify`, `verify_prehash`, `verify_mu` and `verify_internal` | Return `false` for every malformed key, signature, context or hint encoding. |
| `message_representative` | Computes the external `mu`. |

| `Randomness` | Value |
| --- | --- |
| `Hedged` | 32 bytes from `crypto.random` |
| `Deterministic` | 32 zero bytes |
| `Given` | A 32-byte value for known-answer tests |

The context string is at most 255 bytes.

Signing branches on no private value and indexes no table with one. The number of rejection-sampling rounds is the only thing it reveals.

The fixtures of the module hold NIST ACVP vectors for key generation, signature generation and signature verification. They also hold vectors that OpenSSL generated.

## std/crypto/slhdsa

| Function | What it does |
| --- | --- |
| `generate` and `generate_seeded` | Return `Keys`. These hold the `3n`-byte seed (`SK.seed`, `SK.prf`, `PK.seed`), the `2n`-byte public key and the `4n`-byte private key. |
| `sign`, `sign_prehash` and `sign_internal` | Take a `Randomness`. |
| `verify`, `verify_prehash` and `verify_internal` | Return `false` for a key, signature or context of the wrong length and for every signature whose recomputed hypertree root differs. |

| `Randomness` | Value |
| --- | --- |
| `Hedged` | `n` bytes from `crypto.random` |
| `Deterministic` | `PK.seed` |
| `Given` | `n` bytes for known-answer tests |

The context string is at most 255 bytes. WOTS+, XMSS, the hypertree and FORS are module-private.

Secret seeds only enter hash inputs, so signing branches on no secret and indexes no table with one. An `s` set signs in a few seconds and key generation costs a full top-layer tree.

## std/crypto/falcon

`std/crypto/falcon` does not implement FIPS 206, whose hashing and encodings may differ.

### Falcon verification

`verify(level, public, message, signature)` takes the public key and the signature. The public key is the header byte `0x09` or `0x0a`, then `h` in 14-bit coefficients. The signature is the header byte `0x39` or `0x3a`, the 40-byte nonce and the compressed `s2`, unpadded or padded with zeros to `signature_size(level)` bytes. It returns `false` for every non-canonical encoding:

- a wrong length or header
- a public key coefficient of 12289 or more
- a compressed coefficient beyond 2047
- `-0`
- non-zero trailing bits
- partial or non-zero padding

`verify` does not support the uncompressed signature format or the key-recovery mode.

### Falcon signing

| Function | What it does |
| --- | --- |
| `sign(level, private, message, randomness)` | Takes the private key of the known-answer files. Returns a signature padded to `signature_size(level)`. |
| `sign_internal(level, private, message, nonce, seed)` | Follows the round-3 NIST API path, with the 40-byte nonce and 48-byte sampler seed that the known-answer harness draws. Returns the signature at its natural length. |

The private key of the known-answer files has header byte `0x59` or `0x5a`. After it come `f` and `g` in 6-bit or 5-bit coefficients, and `F` in 8-bit coefficients. `sign` recomputes `G`.

When the compressed `s2` does not fit, signing samples again with the same nonce, as `falcon_sign_dyn` of the reference implementation does. `randomness` is `Hedged`, 48 bytes from `crypto.random`, or `Given` 48 bytes. SHAKE256 draws the nonce from it, and then the sampler seed of each attempt.

### Falcon sampling and arithmetic

Signing is the dynamic-tree variant of the reference implementation. Each attempt rebuilds the FFT-domain LDL tree, and ffSampling runs over it. SamplerZ combines the RCDT base sampler with BerExp over a ChaCha20 stream.

Signing computes in native `f64`:

| Target | `f64` is |
| --- | --- |
| amd64 | SSE2 |
| `browser/wasm32` | WebAssembly `f64` |

Both are IEEE 754 binary64 with round-to-nearest-even and no fused multiply-add. This is the arithmetic that the native build of the reference implementation relies on and the integer emulation reproduces. As in the reference implementation, the secret key reaches a branch only in two places. These are the validity checks of the key and the norm test of each attempt. It reaches no table index.

### Falcon key generation

| Function | What it does |
| --- | --- |
| `generate_seeded(level, seed)` | Derives `Keys` (the seed, the public key and the private key) from 48 bytes with SHAKE256, as the known-answer files do. |
| `generate(level)` | Draws the seed from `crypto.random`. |

`F` and `G` come from the NTRU solver of the reference implementation. The solver descends through field norms with big integers in residue number system form over 31-bit primes. It lifts back with Babai reduction in the FFT domain.

### Falcon fixtures

The fixtures check the key pair and the full `sm` of a subset of round-3 known-answer entries, including the 1281-byte Falcon-1024 signature. They also check the padded signatures against `falcon_sign_dyn` of Falcon-impl-20211101.

## std/crypto/fhe/ring

The ring is `Z_Q[X] / (X^N + 1)`. `N` is a power of two. `Q` is a product of primes below 2^61 that are `1` modulo `2N`.

### FHE ring modular arithmetic

| `Modulus` holds | Functions |
| --- | --- |
| A prime with its Barrett constant `floor(2^128 / q)` | `reduce_wide`, `mul_mod`, `add_mod`, `sub_mod`, `power_mod`, `inverse_mod`, `centre` |
| Shoup's precomputed multiplication by a constant | `shoup`, `mul_shoup` |
| A 128-by-64-bit quotient | `divide_wide` |

| Function | What it does |
| --- | --- |
| `is_prime` | Tests a number with Miller-Rabin and the first twelve prime bases, which decide every 64-bit input. |
| `ntt_primes` | Lists primes of a bit size that support a degree, largest first. |

### FHE ring transforms

`Ntt` is the negacyclic number-theoretic transform of one prime (`forward`, `backward`). It uses Cooley-Tukey and Gentleman-Sande over bit-reversed powers of the smallest primitive `2N`-th root. Microsoft SEAL picks the same root. So a transform equals the transform of SEAL.

### FHE ring bases and polynomials

A `Basis` is a list of such primes (`basis`, `slice`, `join`, `product`). A `Poly` holds one residue polynomial per prime, as coefficients or as transforms, as the caller decides.

A `Poly` has these operations:

- `add`, `sub` and `negate`
- `mul` of transforms
- `mul_add_into` and `mul_scalar`
- `to_transform` and `from_transform`
- the automorphisms `X -> X^g`
- `compose`

This table describes the automorphisms and `compose`:

| Operation | What it does |
| --- | --- |
| `automorphism` | The automorphism `X -> X^g` on coefficients. |
| `automorphism_table` and `permute` | The automorphism `X -> X^g` on transforms. |
| `compose` | The Chinese remainder of each coefficient as a centred `std/big` integer. |

### FHE ring basis conversions

The conversions of Halevi, Polyakov and Shoup (CT-RSA 2019) stay in the residues.

| Function | What it does |
| --- | --- |
| `extension` and `extend` | Lift coefficients to another basis exactly. They choose the representative in `-Q/2..Q/2`. |
| `scaler` and `scale` | Compute `round(t * x / D)` for `D` a leading part of the source basis. This is BFV decryption and the scaling step of the BFV product. |
| `divide_round_last` and `divide_round_last_transform` | Divide by the last prime with rounding. This is CKKS rescaling, modulus switching and the end of key switching. |

The functions sum the rounding terms in 128-bit fixed point, not in floating point.

### FHE ring samplers

The samplers draw from a `Stream`:

| Function | Stream |
| --- | --- |
| `stream` | The ChaCha20 keystream of a key from `crypto.random` |
| `seeded_stream` | The ChaCha20 keystream of a given 32-byte seed |

They produce `uniform` residues, `ternary` coefficients and `gaussian` samples. For a standard deviation up to 64, `gaussian` scans a whole cumulative table cut at six deviations. So its time does not depend on the sample. Above that it uses the Box-Muller transform.

`turn` gives the cosine and sine of a rational fraction of a turn without `std/math`. So the module builds static and for `browser/wasm32`.

### FHE ring constant-time behaviour

Reduction, transforms, conversions and sampling branch on no coefficient value. `uniform` rejects samples, which reveals nothing about the accepted ones.

## std/crypto/fhe/rlwe

A `Context` holds the ciphertext primes `q_0..q_L`, one special prime `P` at least as large as each of them, and the error deviation. A ciphertext at level `l` has residues for `q_0..q_l`.

| Function | What it does |
| --- | --- |
| `chain_primes` | Picks the primes that Microsoft SEAL's `CoeffModulus::Create` picks for a list of sizes. |
| `max_modulus_bits` | Returns Table 1 of the HomomorphicEncryption.org security standard for a ternary secret at 128, 192 and 256 classical bits (`Security`), as SEAL's `hestdparms.h` lists it. |
| `secret_key` | Draws a ternary secret. |
| `public_key` | Makes an encryption of zero over `Q * P`. |
| `encrypt_zero` | Encrypts zero under the public key over `Q * P` and divides by `P` with rounding, as SEAL does. So a fresh error is the rounding error. |

`SwitchingKey` is hybrid key switching with the special prime and one digit per ciphertext prime. Digit `i` encrypts `P * g_i * s'`. `g_i` is the CRT idempotent of `q_i`.

| Function | What it does |
| --- | --- |
| `switch_key` | Centres the residues of a polynomial at any level, lifts them, multiplies, sums and divides by `P`. |

Centred digits have mean zero, which keeps the switching error even across the CKKS slots. SEAL's digits lie in `0..q_i`. Their mean of `q_i / 2` gathers about 4 bits more error into the slots near `1`.

| Function | What it does |
| --- | --- |
| `relinearization_key` | Switches from `s^2`. |
| `generate` | Returns the secret, public and relinearization keys as `Keys`. |
| `galois_keys` | Switches from `s(X^g)` for the elements of a list of rotation steps and, on request, conjugation. |
| `rotation_element` | Gives `3^k` modulo `2N`. |
| `conjugation_element` | Gives `2N - 1`. |
| `relinearize` | Turns three parts into two. |
| `apply_galois` | Maps a pair through `X -> X^g` and switches it back under `s`. |

Both schemes share these steps. `phase` evaluates a ciphertext of any number of parts at the secret.

## std/crypto/fhe/bfv

| Function | What it does |
| --- | --- |
| `Parameters` | Names the degree, the plaintext modulus `t`, the ciphertext prime sizes, the special prime size and a `Security` level. |
| `context` | Rejects a product of primes above the standard's bound (`Error.ModulusTooLarge`) as well as malformed sizes. |
| `default_parameters` | Is degree 8192, `t = 65537` and primes of 43, 43, 44 and 44 bits with a 44-bit special prime: 218 bits, the 128-bit bound and SEAL's `BFVDefault(8192)`. |
| `encode` and `decode` | When `t` is a prime `1` modulo `2N`, batch `N` integers into two rows of `N/2` slots with the layout of SEAL's `BatchEncoder`, so the same values give the same plaintext. |
| `generate` | Returns the secret, public and relinearization keys. |
| `galois_keys` | Returns the keys for row rotations and the row swap. |
| `encrypt` | Adds `round(Q * m / t)` to an encryption of zero. |
| `decrypt` | Computes `round(t * phase / Q)` with the HPS scaler. |

The operations:

- `add`, `sub`, `negate`, `add_plain`, `multiply_plain`
- `multiply`
- `relinearize`, `multiply_relinearize`, `rotate_rows`, `swap_rows`
- `switch_down` (modulus switching to the next level)

`multiply` computes the tensor product with HPS. It extends exactly to an auxiliary basis of 61-bit primes larger than `t * N * Q`. It multiplies there, scales by `t / Q` into the auxiliary primes and extends back.

`noise_budget` is SEAL's invariant noise budget, `log2(Q) - log2(|t * phase|) - 1`. At the default parameters a fresh ciphertext has about 150 bits of budget, and each product takes about 29. Five successive squarings decrypt while the sixth does not, as with SEAL 4.1.

Key generation takes about 18 ms and a product with relinearization about 32 ms on one core of a 12-thread desktop.

## std/crypto/fhe/ckks

| Function | What it does |
| --- | --- |
| `Parameters` | Names the degree, the bit size of the default scale, the ciphertext prime sizes, the special prime size and a `Security` level. |
| `context` | Rejects a product of primes above the standard's bound (`Error.ModulusTooLarge`), an unlisted degree, prime sizes outside 20 to 60 bits or above the special prime, and a scale not below the first prime. |
| `default_parameters` | Is degree 8192, scale `2^40` and primes of 60, 40 and 40 bits with a 60-bit special prime, the parameters of SEAL's `ckks_basics` example. |
| `encode` and `encode_at` | Place up to `N/2` `Complex` values in the slots with the inverse canonical embedding. Slot `i` is the value at `zeta^(3^i)`, in SEAL's `CKKSEncoder` order, so the same values and scale give the same plaintext. |
| `decode` | Reverses it. |
| `encrypt` | Adds the plaintext to a public encryption of zero. |

The operations:

- `add`, `sub`, `negate`, `add_plain`, `multiply_plain`
- `multiply` (three parts, at the product of the scales)
- `relinearize`
- `rescale` (division by the last prime with rounding, dividing the scale by it)
- `multiply_rescale`
- `drop_to` (a lower level at the same scale)
- `rotate` and `conjugate`

Operands must agree in level, scale and number of parts. A product whose scale would not fit below its level's primes fails with `ScaleOutOfBounds`.

`precision` is `-log2` of the largest distance between two vectors. The table compares this module with SEAL 4.1 at the default parameters, in bits:

| Ciphertext | This module | SEAL 4.1 |
| --- | --- | --- |
| A fresh ciphertext | about 26.7 | 26.6 |
| A rescaled square | 25.5 | 25.6 |
| A fourth power | 23.9 | 23.7 |
| A rotation or conjugation | 24.4 | 19.2 to 19.9 |

The rotations gain because key switching centres its digits.

A product with relinearization and rescaling takes about 7 ms on one core of a 12-thread desktop, against 3.2 ms for SEAL 4.1.

## std/crypto/fhe/tfhe

Each ciphertext encrypts one bit. The module evaluates every binary gate on the bits and refreshes the result.

### TFHE ciphertexts

A `Ciphertext` is a learning-with-errors sample of 32-bit torus elements (`x / 2^32` of a turn) under a binary key. `true` is the phase `1/8` and `false` is the phase `-1/8`.

`encrypt` and `decrypt` read the sign of the phase. `phase` gives it, and `constant` makes a bit anyone can read.

### TFHE parameters

`Parameters` names these and the two standard deviations:

| Name | Holds |
| --- | --- |
| `n` | The mask size. |
| `N` | The accumulator degree. |
| `l` | The gadget digits and their bits. |
| `t` | The key-switching digits and their bits. |

`context` rejects:

| Input | Rejected when |
| --- | --- |
| Degree | It is not a power of two from 2 to 2^15. |
| Mask | It is empty. |
| Gadget | It is empty, has digits wider than 16 bits or reaches below 32 bits. |
| Key-switching digits | They are missing or reach below 31 bits. |
| Deviation | It is negative or not finite. |
| Gadgets and degrees | Their exact products could wrap the prime (`Error.ProductOverflow`). |

`default_parameters` is the library's `default_128bit_gate_bootstrapping_parameters`. It has these values:

- `n = 630`
- `N = 1024`
- `l = 3` digits of 7 bits
- `t = 8` digits of 2 bits
- deviations `2^-15` and `2^-25`

The library estimates these values at 129 bits of security. The module does not check other parameters against an estimate.

### TFHE keys

`generate` returns a `SecretKey` and a `CloudKey`. The cloud key holds:

- one ring encryption of each bit of the mask key, in transform form (about 124 MB at the defaults)
- the key that switches the accumulator's key back to the mask key

### TFHE gates

| Function | What it does |
| --- | --- |
| `apply` | Evaluates `And`, `Or`, `Nand`, `Nor`, `Xor`, `Xnor` and the four gates with one negated input (`AndNy`, `AndYn`, `OrNy`, `OrYn`). It adds the inputs, adds an offset of an eighth or a quarter of a turn, and bootstraps once. So the output noise does not depend on the noise of the inputs. |
| `not` | Negates a ciphertext without bootstrapping. |
| `mux` | Selects between two bits with two bootstrappings and one key switch. |

### TFHE bootstrapping

A bootstrapping:

1. Reduces the mask to multiples of `1/2N`.
2. Rotates the accumulator `X^b` by one controlled multiplexer per mask element, an external product of the gadget digits of the accumulator with the bootstrapping key.
3. Extracts the constant coefficient and key switches.

### TFHE exact arithmetic

The module computes the products of a digit polynomial and a key polynomial exactly, modulo one 60-bit prime, with a number-theoretic transform from `std/crypto/fhe/ring`. It sums the products of all digit rows in 128 bits before one reduction. So no floating-point rounding enters the noise, and the measured variances equal the formulas to within a few percent.

### TFHE timings

A gate takes about 0.25 s on one core. Generating the cloud key takes about 1.3 s.

## std/crypto/jose

The module also has these functions:

- `asymmetric_algorithms` lists the public key algorithms.
- `token_kid` and `token_typ` read the key id and the type from a token header.
- `sign_typed` signs with a `typ` other than `JWT`. `Options.typ` makes `verify` require one. `verify` compares it without regard to case and drops a leading `application/`.
- `thumbprint` returns the RFC 7638 SHA-256 thumbprint of a `Jwk`.
- `sign_flattened` and `verify_flattened` write and check the flattened JSON serialization of RFC 7515 section 7.2.2, as ACME uses it. A `Protected` header holds `alg`, `kid`, `nonce`, `url` and an embedded `jwk`.

## std/crypto/password

Argon2id, scrypt and PBKDF2 hashes are PHC strings. The scrypt code follows RFC 7914 and checks its memory limit before it allocates. The bcrypt code writes `$2b$` strings and rejects passwords over 72 bytes. `bcrypt_pbkdf` is the key derivation of OpenBSD that OpenSSH uses for private keys. The `crypt(3)` hashes of `/etc/shadow` are SHA-256-crypt `$5$`, SHA-512-crypt `$6$` and yescrypt `$y$`.

`verify` handles all of them and `$2a$` and `$2y$` bcrypt strings. Argon2id hashes with `std/crypto/blake2b`.

For `/etc/shadow`, `verify` reads the strings that libxcrypt's `crypt(3)` writes:

- `$5$` and `$6$` SHA-crypt, with an optional `rounds=` field
- `$y$` yescrypt in its `j` (read-write), `.` (scrypt) and `/` (write-once) flavors

`verify` refuses a yescrypt string that would need more than 1 GiB. `hash_sha512_crypt` and `hash_yescrypt` write them with a random salt.

## std/crypto/sasl

`start` takes the user, the prepared secret and a nonce. `first` returns the client-first-message. `final` turns the server-first-message into the client-final-message with its proof. `verify` checks the server signature in constant time.

Failures are `Malformed`, `Unsupported` (a mandatory extension) and `Rejected`. `std/sql/postgres` runs SCRAM-SHA-256 through it. `std/mongo` runs SCRAM-SHA-256 and SCRAM-SHA-1 through it. The caller prepares the secret.

## std/crypto/der

`std/crypto/der` reads and writes DER. Reading has these functions:

- `reader`, `read`, `peek`, `done`, `expect`, `enter`, `finish` and `whole`
- `unsigned`, `small_int`, `boolean`, `bits`, `named_bits`, `oid` and `time` for the primitive types

The reader rejects indefinite and non-minimal lengths. Writing has these functions:

- `encode`
- `integer`
- `sequence`
- `set`
- `octet_string`
- `bit_string`
- `utf8_string`
- `object_identifier`
- `time_value`
- `trim_zeros`

| Function | What it does |
| --- | --- |
| `object_identifier` | Writes from dotted text. |
| `time_value` | Writes a `UTCTime` for 1950 to 2049 and a `GeneralizedTime` for other years in 0001 to 9999. |
| `trim_zeros` | Drops the leading zero bytes of a big-endian magnitude. |
| `prime256v1` and `secp384r1` | Return the named-curve OIDs that `std/crypto/ecdsa` and `std/crypto/x509` share. |

`std/crypto/x509`, `std/crypto/rsa` and `std/crypto/ecdsa` use this module.

## std/crypto/x509

Certificate status: `Certificate` carries these fields:

- `subject_key_id`
- `ocsp_urls`
- `issuer_urls`
- `crl_urls`
- `ocsp_no_check`
- `must_staple`

| Function | What it does |
| --- | --- |
| `parse_crl`, `crl_lookup`, `verify_crl` and `crl_status` | Read revocation lists. |
| `ocsp_request`, `parse_ocsp` and `ocsp_status` | Build and check OCSP exchanges. |
| `verify_chain` | Applies a `Revocation` policy. |

See Certificate status.

Writing:

| Function | What it does |
| --- | --- |
| `generate_private_key` | Makes P-256, P-384 or Ed25519 keys (`KeyType`). |
| `public_key_info`, `private_key_der`, `sec1_private_key_der`, `private_key_pem`, `certificate_pem` and `pem_encode` | Encode keys and certificates. |
| `create_certificate` and `create_self_signed` | Write a v3 certificate from a `Template` with `Extension`s. |
| `create_request`, `parse_request` and `check_request_signature` | Write and check PKCS#10 requests. |

`Certificate.authority_key_id` holds the authority key identifier.

## std/acme

| Name | What it does |
| --- | --- |
| `connect` | Reads a directory and returns the `Client`. |
| `new_account`, `find_account`, `refresh_account`, `update_account`, `change_key` and `deactivate_account` | Manage an `Account`. |
| `new_order`, `get_order`, `get_authorization`, `respond`, `wait_authorization`, `wait_order`, `finalize` and `download_chain` | The steps of an order. |
| `obtain` and `csr_for` | `obtain` runs the steps of an order with `Solvers` and returns the `Issued` certificate. `csr_for` builds the request. |
| `revoke` and `revoke_with_key` | Revoke a certificate. |
| `renewal_info` and `renewal_id` | Implement RFC 9773. |
| `manager` | Keeps certificates renewed in a `Store` (`memory_store`, `directory_store`). Control it with `start`, `stop`, `run_once`, `renew_now`, `status` and `source`. |
| Challenge solvers | The parts that prove control of a name, listed after this table. |
| `dns_persist_name`, `dns_persist_value`, `dns_persist_strings`, `parse_dns_persist` and `account_hash_uri` | Write and read the `PersistRecord` of DNS-PERSIST-01. |
| `alpn_protocol` and `acme_identifier_oid` | The constants that name the TLS-ALPN-01 protocol and extension. |
| `describe` | Writes an `Error` as text. See ACME. |

The challenge solvers have these parts:

- `challenges` with `put_token`, `drop_token`, `put_certificate` and `drop_certificate`
- `http01_handler`, `serve_http01` and `tls_alpn_source`
- `DnsRecords` and `PersistentDns`
- the helpers `key_authorization`, `dns01_name`, `dns01_value`, `http01_path`, `tls_alpn_server_name` and `tls_alpn_credentials`

## std/crypto/x509/fetch

`std/crypto/x509/fetch` has these parts:

- `ocsp`, which sends a request with GET when it is under 255 bytes and with POST otherwise
- `crl`, which downloads a list
- `fetcher`, which returns the `x509.Fetcher` that `Revocation.fetcher` takes
- `client`, which returns the `*http.Client` that they run on

It is a module of its own because `std/http` imports `std/tls`, which imports `std/crypto/x509`.

## std/time

`std/time` has these parts:

- `now`, which returns Unix seconds
- `now_millis` and `now_nanos`, which read the wall clock at finer resolution
- `monotonic`, which returns nanoseconds, and `monotonic_millis`
- `sleep_for`, which rounds up to whole milliseconds
- `after`
- `Timer` and `Ticker`, whose channels work in `select`
- `Stopwatch`

The calendar and zone types live in the submodules below, one module per type. So `d.plus(span.days(3))` resolves to `date.plus`.

## std/time/duration

`std/time/duration` has these parts:

- constructors from `nanoseconds` to `hours`, and `from_seconds_f64`
- arithmetic: `plus`, `minus`, `times`, `divide`, `ratio`, `negate` and `abs`
- `try_` forms of the arithmetic, which return an optional
- plain forms, which panic on overflow
- `round` and `truncate`, with a `Rounding`
- comparison
- `to_string`, which writes ISO 8601 such as `PT1H30M`
- `friendly`, which writes a form such as `1h 30m`
- `parse`, which reads both forms and fails at the offset of the first bad character

## std/time/timestamp

`std/time/timestamp` has these parts:

- `now`
- `from_unix`, in seconds, milliseconds or nanoseconds
- `plus` and `minus`, which take a `Duration`
- `until` and `since`
- `round` and `truncate`
- RFC 3339 `to_string` and `parse`: `parse` requires an offset and reads `:60` as `:59`
- `to_http_date` and `parse_http_date`, which use IMF-fixdate, RFC 850 and asctime

## std/time/clock

A `Manual` clock moves with `advance` and `set`. Its sleep records the wait in `sleeps` and advances the clock without waiting. So code that asks for the time and waits can be tested without sleeping.

## std/time/span

`std/time/span` has these parts:

- `Unit`
- `Diff`, with the fields `largest`, `smallest`, `increment` and `mode`
- `to_duration` and `from_duration`
- `of_calendar`, which takes calendar counts and a time duration
- `of_elapsed` and `step_of`, which round an exact elapsed time by a `Diff`
- `round_fraction`, which does the rounding that every difference shares
- ISO 8601 `to_string`, which writes a form such as `P1Y2M3DT4H`
- `friendly` and `parse`

## std/time/date

`std/time/date` has these parts:

- `Month`, `Weekday` and `IsoWeek`
- `plus` and `minus` by `Span`, with month-end clamping
- `until` and `since`, with a `Diff`
- `next_weekday` and `on_or_next`
- `range`
- ISO 8601 `to_string` and `parse`, for calendar, ordinal and week dates
- `format` and `parse_with`, which work over a pattern

## std/time/timeofday

`plus` fails past midnight and `plus_wrapping` wraps. The module also has these functions:

- `until`, `round` and `truncate`
- `to_string` and `parse`
- `format` and `parse_with`, which use a pattern

## std/time/zone

`Zone` is a shared value. A program decodes it once, from one of these:

- `named`, which reads the host database, using the directory in `ZONEINFO` first, or the embedded `std/time/tzdata` on a system without `/usr/share/zoneinfo`
- `load_from`, which takes any `fn(str) -> u8[]?`
- `local`, which uses `TZ`, then `/etc/localtime` and `/etc/timezone` on Linux or the system zone on Windows, and UTC last
- `from_posix`, `decode`, `utc` or `fixed`

`fixed_offset` returns the offset of a zone that `fixed` made.

These functions query a zone:

- `info_at`
- `candidates`, which returns `One`, `Overlap` or `Gap` for a civil time
- `next_transition`, `previous_transition` and `transitions`

`named` reads a zone file from the directory in `ZONEINFO`, then from `/usr/share/zoneinfo`. A system without that directory reads `std/time/tzdata`. These systems are Windows, a container without the database, and `browser/wasm32`, which has no files. Where `/usr/share/zoneinfo` exists, `named` does not read the embedded database. So a name that neither directory has is `UnknownZone`.

On Windows `local` reads the system zone's key name with `GetDynamicTimeZoneInformation`. It maps the key name to an IANA name through `windows_zones.txt`, the territory `001` rows of CLDR 48.0 `common/supplemental/windowsZones.xml`. `compiler/tablegen windowszones <cldr common> std/time/zone` writes the table. `windows_zones_name_embedded_zones` in `compiler/tests/tablegen` fails when the table names a zone that `std/time/tzdata` lacks.

A key name the table lacks gives UTC. `local` does not read the switch that turns daylight saving adjustment off. On `browser/wasm32` `local` is UTC.

## std/time/tzdata

A program links the data only when `source`, `names` or `zone.named` is reachable. `zoned.parse`, `zoned.parse_with_options` and `zone.local` reach `zone.named`. So a program that calls one of them carries the database, about 220 KB.

## std/time/zoned

A `Zoned` comes from a civil time with a `Disambiguation` or with `strict`. The `Disambiguation` values are `Compatible`, `Earlier`, `Later` and `Reject`.

| Function | What it does |
| --- | --- |
| `plus` | Takes a `Span`. It moves calendar units on civil dates and time units by elapsed time. |
| `plus_duration` | Moves by exact elapsed time. |
| `until` and `since` | Take a `Diff`. |
| `to_string` | Writes RFC 9557 text, such as `2026-11-11T10:00:00+00:00[Europe/London]`. |
| `parse` | Rejects a written offset that disagrees with the zone. `parse_with_options` takes an `OffsetPolicy` for that case. |

The module also has these functions:

- `start_of_day`, `hours_in_day`, `series` and `round`
- `to_rfc3339` and `to_rfc2822`
- `format` and `parse_with`, which use a pattern

## std/time/pattern

`compile_in` takes `Layouts`, so it accepts `%x`, `%X` and `%c`. `datefmt.layouts` fills them from the standard patterns of a locale. `compile` rejects those three with `Unsupported`.

The verbs are `%Y %y %C %m %d %e %j %b %B %a %A %u %w %U %W %V %G %H %I %M %S %f %N %p %P %z %:z %::z %Z %s %F %T %R %D %% %n %t`. The flags are `-`, `_`, `0` and `^`. Parsing is strict, and every error carries a byte offset.

## std/time/humanize

`ago_in` and `relative_in` take a `locale.Locale` and write the relative-time patterns of that locale.

## std/locale

| Name | What it does |
| --- | --- |
| `parse` | Reads a BCP 47 tag and canonicalises its aliases. It keeps the `-u-` keys `nu`, `ca`, `co`, `hc` and `cu` as the `numbering`, `calendar`, `collation`, `hour_cycle` and `currency` fields of `Locale`. It loads the data of the locale and its parents. |
| `chain` | Lists the identifiers that serve a locale, most specific first and ending in `root`. An example is `es-MX`, `es-419`, `es`, `root`. CLDR parent overrides apply, such as `en-AU` to `en-001`. |
| `parse_with` | Takes the blobs of a generated `data.chain_<id>()` instead. |
| `root`, `tag`, `maximize` and `minimize` (likely subtags) | Complete the module. |
| `Error` | `Empty` or `Malformed(subtag)`. |

## std/locale/data

`std/locale/data` holds one blob per CLDR locale (1122 identifiers). It also holds these tables, and each one is `embed`ded:

- the alias table
- the likely-subtag table
- the parent table
- the numbering-system table
- the currency table
- the day-period table
- the week table
- the plural rules
- the collation tables

`blob_by_id` reaches every blob. `chain_<id>()`, one per identifier, reaches only the blobs of one chain. A program links only the data that its calls reach.

## std/locale/decimal

`round_places`, `round_significant` and `round_increment` round under a `Mode`. The modes are ceil, floor, expand, trunc and the five half modes.

## std/locale/plural

`Operands` has these fields:

- `i`
- `v`
- `f`
- `w`
- `t`
- `e`

`operands_of_int`, `operands_of_text` and `operands` build it. Then `cardinal`, `ordinal`, `category_of` and `range` give a plural category. `range` gives the category of a number range.

`Category` is one of these:

- `Zero`
- `One`
- `Two`
- `Few`
- `Many`
- `Other`

`name` is its CLDR keyword.

## std/locale/numfmt

`currency` is an ISO 4217 code. `CurrencyDisplay` shows it in a `CurrencySign`, with `CurrencyUsage`.

| Type | Variants |
| --- | --- |
| `Style` | Decimal, percent or currency. |
| `Notation` | Standard, scientific, engineering or compact (`CompactDisplay` short or long). |
| `CurrencyDisplay` | Symbol, narrow symbol, code, plural name. |
| `CurrencySign` | Standard or accounting. |
| `CurrencyUsage` | Standard or cash digits. |
| `SignDisplay` | Auto, always, never, except-zero or negative. |
| `Grouping` | Auto, always, min2 or off. |

The digit options are these:

- `minimum_integer`
- `minimum_fraction`
- `maximum_fraction`
- `minimum_significant`
- `maximum_significant`
- `rounding_mode` (a `decimal.Mode`)
- `rounding_increment`
- `trailing_zeros`

The `-u-nu` key of the locale sets the numbering system. `localize_digits` and `decimal_separator` expose the digit and separator choices. The errors are `MissingCurrency`, `UnknownCurrency` and `InvalidDigits`.

## std/locale/datefmt

`Moment` is a civil date, a time of day and an optional offset and zone id. `from_date`, `from_time`, `from_datetime` and `from_zoned` build it.

`Options` takes:

| Option | Detail |
| --- | --- |
| `date_style` and `time_style` | `Length` full, long, medium or short. |
| `skeleton` | Matched against the available formats of the locale. |
| `hour_cycle` | `Auto` follows the `-u-hc` key and then the locale. |

| Function | What it does |
| --- | --- |
| `format` | Writes one value. |
| `format_range` | Writes an interval. |
| `pattern` | Returns the CLDR pattern. |
| `layouts` and `names` | Feed `pattern.compile_in`. |

`Error` is one of these:

- `EmptyRequest`
- `MissingDate`
- `MissingTime`
- `MissingZone`
- `InvalidSkeleton`
- `NoLayout`

## std/locale/collate

`Options` choose how strings compare:

- `Alternate`, which is non-ignorable or shifted
- `Strength`, from primary to identical
- `SecondaryOrder`, for backwards secondary weights
- `CaseFirst`
- `numeric`

`root` and `for_locale` build a `Collator` from the root table and the CLDR tailoring of the locale. The comparison functions are `compare`, `equal` and `compare_runes`. The sort functions are `sort_key`, `sort_key_runes` and `sort`.

## std/text

The number functions are:

- integer parsing in any base from 2 to 36
- correctly rounded float parsing, which allocates only to expand a decimal when digits beyond the 19th decide the rounding
- `parse_bool`, `radix` and `hex`
- hex encoding
- `digit` and `hex_digit`, which give the value of one digit byte in a base or in hex
- `append_hex` and `parse_hex_at`, which write and read a fixed number of hex digits
- `fixed(x, places)`, which rounds half to even on the exact binary value

### Text trimming and splitting

The functions are:

- `trim` with its start, end, prefix and suffix forms
- `fields`
- `chars`
- `join`

| Function | What it does |
| --- | --- |
| `split` | Splits on a byte. |
| `split_str` | Splits on a string (an empty separator splits into code points). |
| `lines` | Drops a final empty line and drops `\r` before `\n`. |

### Text searching and rewriting

The search functions are:

- `index`
- `last_index`
- `contains`
- `count`
- `starts_with`
- `ends_with`

The rewriting functions are `repeat` and `replace`.

| Function | What it does |
| --- | --- |
| `upper` and `lower` | They work on ASCII and return their argument when no byte changes. |
| `equal_fold` and `starts_with_fold` | They ignore case and allocate nothing. |

### Text widths and encoding

The width functions are `char_count`, `from_char`, and `pad_left` and `pad_right`, which pad to a width in code points.

| Function | What it does |
| --- | --- |
| `append` and `append_char` | Append onto a `u8[]`. |
| `char_len` and `put_char` | Encode one code point into a buffer, and are the only UTF-8 encoder. |

The module also handles comma-separated token lists.

### Text cuts, quoting and other helpers

| Function | What it does |
| --- | --- |
| `cut` and `last_cut` | Return a `Cut` of `before`, `after` and `found`. |
| `strip_prefix` and `strip_suffix` | Return `str?`. |

The module also has these functions:

- `split_n`
- `title`
- `quote` and `unquote`, which use backslash, `\x`, `\u` and `\U` escapes and fail with `QuoteError`
- `edit_distance`, which works over code points
- `wrap`, which wraps to a width
- `is_ascii`, `is_digits` and `reverse`

### Text helpers

| Function | What it does |
| --- | --- |
| `is_scalar` | Tells whether a `u32` is a Unicode scalar value. |
| `lead_len` | Gives the length of the UTF-8 sequence a lead byte starts. |
| `trailing_backslashes` | Counts the backslashes that end a line. |
| `parse_u64` and `parse_uint` | Parse unsigned digits. |
| `digit_char` | Writes one digit. |
| `position(s, at)` | Turns a byte offset into a `Position` of line and column counted from 1. |
| `float32_bits` and `float32_from_bits` | Convert between an `f32` and its bits. |
| `float_decimal` | Writes a float in the decimal form that TOML and YAML share. |
| `float_diagnostic` | Writes a float in the form of CBOR's diagnostic notation. |
| `quote_ascii` | Writes a string as a double-quoted ASCII literal. |

## std/text/table

Widths use `unicode.text_width` and ignore ANSI sequences. `align` and `align_tabbed` align tab-separated cells like Go's `tabwriter`.

## std/text/number

Arithmetic is exact. `grouped_in`, `percent_in`, `compact_in` and `currency_in` take a `locale.Locale`. They write these parts of that locale:

- the separators
- the digits
- the percent sign
- the compact words
- the currency patterns

## std/uri

| Function | What it does |
| --- | --- |
| `escape` | Leaves the unreserved bytes. |
| `escape_form` | Writes a space as `+`. |
| `escape_target` | Encodes only the bytes a request target cannot hold and keeps existing escapes. |
| `escape_where` | Takes the set to keep. |
| `unescape` | Returns `str?` and is `none` on a bad escape. |
| `unescape_lossy` | Leaves a bad escape in place. |
| `unescape_form_lossy` | Also reads `+` as a space. |
| `encode_form` | Writes a list of `Field`s as `application/x-www-form-urlencoded`. |
| `parse_query` | Reads one into a `[str: str]` where the last value of a name wins. |
| `scheme_end`, `without_fragment`, `remove_dots` and `resolve` | Follow RFC 3986 section 5, working on strings. |

## std/builder

The functions are:

- `write`
- `write_bytes`
- `write_byte`
- `write_char`
- `write_i64`
- `write_f64`
- `write_line`
- `write_repeat`
- `write_join`
- `len`
- `capacity`
- `reserve`
- `truncate`
- `reset`
- `to_str`
- `to_bytes`

## std/regex

`std/regex` has linear-time regular expressions in the RE2 style. It has these parts:

- `compile` and `compile_with`, with `Flags`
- `generated`, which compiles a pattern into specialised code at build time
- `is_match`, `find`, `full_match` and `find_all`
- `replace_all`, which takes a closure that receives each `Match`
- `split` and `split_n`

A match offers these functions, with byte offsets: `start`, `end`, `text`, `group` and `span`. `(?i)`, `\w` and `\b` follow Unicode. `(?m)` ends a line at `\n`, `\r` or `\r\n`.

## std/ui/islands

The module has these parts:

- a `Theme` of colour tokens made from a `Scheme` accent, and twelve schemes
- spacing and type sizes
- islands, buttons, tabs, menus and a menu bar
- panel headers, tool strips and the insets that line their content up with the rows below at every display scale
- popovers, tooltips and dialogs on one frame, drawn as a window of its own: a title bar with a close button that moves it, a body in an island, a row of buttons and edges that resize it
- split panes, side by side or one above the other, sized in pixels or by share, with a draggable handle
- a commit graph: the lanes of a history and the cells that draw them beside its rows
- a spinner and rows that show an operation running
- a confirmation that opens while a check of what it would lose runs
- a drawn title bar, pickers and completion lists
- code blocks with a gutter
- a scrolling data grid (`sheet_view`)
- glow and grain backdrops
- the Lucide icons it draws

## std/unicode

| Area | Functions |
| --- | --- |
| Properties | `category`, `is_letter`, `is_upper`, `is_lower`, `is_digit`, `is_space`, `is_punct`, `is_identifier_start` and the other predicates; `east_asian_width`, `display_width` and `text_width`; `script`. |
| Case mapping | `to_upper`, `to_lower` and `to_title`, and `upper` and `lower`, which apply SpecialCasing but not the final-sigma or locale rules. |
| Segmentation | UAX #29 `graphemes`, `grapheme_count` and `grapheme_end`; `words`, `word_count` and `word_end`; `sentences`, `sentence_count` and `sentence_end`; and UAX #14 `line_breaks`, which lists the positions where a line may end and marks the mandatory ones, and `line_segments`. |
| UTF-8 helpers | `decode_rune`, `is_invalid`, `encode_rune`, `utf8_valid`, `utf8_to_valid`. |
| Byte order | `Order` is the byte order of UTF-16 and UTF-32, and `bom_order` reads the byte order mark of either width. |

| Data | Unicode version |
| --- | --- |
| Category, width and identifier data | 16.0.0 |
| Script, grapheme break and case data | 17.0.0 restricted to characters assigned in 16.0.0 |
| Word, sentence and line break data | 17.0.0 |

`compiler/tablegen` generates the tables. A table is linked only when a function that reads it is reachable.

## std/unicode/utf16

`join` combines a surrogate pair. `units` reads a byte form into code units. `decode_escape` decodes a `\uXXXX` escape with its trailing pair.

## std/charset

`canonical` accepts the WHATWG labels. The supported encodings are:

- `UTF-8`, `UTF-16LE`, `UTF-16BE`, `UTF-32LE` and `UTF-32BE`
- `ISO-8859-1`, `ISO-8859-2` and `ISO-8859-15`
- `windows-874` and `windows-1250` to `windows-1258`
- `KOI8-R`, `IBM437` and `IBM850`
- `Shift_JIS`, `EUC-KR`, `Big5`, `GBK` and `gb18030`

The ISO 8859 parts are 1, 2 and 15, and the Windows code pages are 874 and 1250 to 1258.

`windows_1252` returns the code point of one windows-1252 byte.

The encodings other than UTF-8, UTF-16 and UTF-32 follow the WHATWG Encoding Standard's decoders, encoders and indexes.

A byte that a single-byte index leaves unassigned gives this result:

| Function | Result |
| --- | --- |
| `decode` | `Malformed` |
| `decode_lossy` | U+FFFD |

`compiler/tablegen charset <index directory> std/charset` writes `tables.bin` and `tables.txt` from the single-byte `index-<name>.txt` files. It also writes one `<name>.bin` per multi-byte index: `jis0208`, `euc-kr`, `big5`, `gb18030` and `gb18030-ranges`. Each `<name>.bin` holds a pointer count, an entry width, the code point of each pointer and the pointers sorted by code point. The encoders binary-search the sorted pointers.

The index directory holds the WHATWG `index-*.txt` files of 2026-11-16. Each file name uses the canonical encoding name, as in `index-ISO-8859-2.txt` and `index-KOI8-R.txt`. The directory also holds `index-IBM437.txt` and `index-IBM850.txt`. They use the same format, and WHATWG does not publish them.

The tables total 344,528 bytes. The compiler links them with any program that reaches `decode` or `encode`, because the label picks the table at run time.

`std/charset` does not provide EUC-JP, ISO-2022-JP or the other WHATWG single-byte encodings.

## std/html

`std/html` has these parts:

- a pull `Tokenizer`
- the tokens it returns: `StartTag`, `EndTag`, `Text`, `Comment`, `Instruction`, `Doctype` and `End`
- `parse`, `parse_fragment` and `parse_body`, which build a `Node` tree
- tree navigation and editing
- `inner_html`, `outer_html` and `reparsable_html`
- CSS selector queries: `compile`, `query`, `query_all`, `matches` and `closest`
- an allow-list sanitizer: `sanitize`, `clean` and `default_policy`
- `unescape` for character references
- `escape` for text and attribute values

## std/markdown

| Name | What it does |
| --- | --- |
| `parse` | Returns a public `Block[]` tree of headings, paragraphs, fenced and indented code, raw HTML blocks, lists with a tight flag, tables with alignment, block quotes and thematic breaks. |
| `parse_inline` | Returns the `Inline[]` spans of a string. |
| `plain_text` | Extracts text from spans. |
| `Renderer` | Carries hooks for code blocks, code spans, headings, HTML blocks, inline HTML and tables that can call back into `render` and `render_inline`. |
| `render` and `to_html` | Produce the HTML `marked` writes with its default options. |

## std/math

The module has these parts:

- libm's trigonometric, hyperbolic, exponential and rounding functions
- the constants `pi`, `tau`, `e`, `infinity` and `nan`, with `is_nan` and `is_inf`
- generic `abs`, `min`, `max`, `clamp` and `compare`
- integer `ipow`, `gcd`, `floor_div` and `floor_mod`
- `checked_add`, `checked_sub`, `checked_mul` and `checked_i64`, which return `none` where `+`, `-`, `*` and `i64(x)` panic

## std/math/stats

These functions compute statistics:

- `sum` and `mean`, which use Neumaier compensated summation
- `median`, `min` and `max`
- sample and population `variance` and `stddev`
- `quantile`, `percentile` and `quantiles`, which use linear interpolation between closest ranks, the default of `numpy.quantile`
- `histogram` and `histogram_edges`, which bin as `numpy.histogram` does and close the last bin
- sample and population `covariance` and Pearson `correlation`

## std/math/complex

`Complex` holds two `f64` parts, and `complex` makes one. These functions work on it:

- arithmetic: `add`, `sub`, `mul`, `div` (Smith's method), `neg` and `scale`
- `conj`, `abs` (computed with `hypot`), `arg`, `polar` and `rect`
- `cexp`, `clog`, `csqrt`, `cpow` and `pow_int`
- `format` and `format_fixed`

The transcendental functions carry a `c` prefix because `exp` and `sqrt` are builtins.

## std/math/matrix

`lu` (partial pivoting) gives an `LU` with these functions:

- `lower`
- `upper`
- `permutation`
- `lu_determinant`
- `lu_solve`

`determinant`, `solve` and `inverse` build on `lu`. `qr` (Householder reflections) gives a thin `QR`, and `least_squares` solves with it. A singular matrix gives `Error.Singular`. A shape mismatch panics.

## std/math/fft

Power-of-two lengths use iterative radix-2. Other lengths use Bluestein's algorithm. The real transforms use the `n / 2 + 1` bins of `numpy.fft.rfft`.

## std/slices

Sorting:

| Function | What it does |
| --- | --- |
| `sort` and `sort_by` | Unstable and in place. They are a quicksort with median-of-three pivots. It recurses into the smaller side and finishes runs of 16 or fewer with insertion sort. |
| `sort_stable` and `sort_stable_by` | A top-down merge sort. |
| `sort_by_key` | Stable. |

`std/slices` also has these functions:

- `reduce`
- `count`
- `find`
- `find_index`
- `first`
- `last`
- `equal`
- `compare`
- `starts_with`
- `ends_with`
- `unique`, which removes adjacent duplicates
- `flat_map`
- `flatten`
- `repeat`
- `lower_bound`
- `binary_search`, which finds the first match
- `binary_search_by`

| Function | What it does |
| --- | --- |
| `take`, `skip`, `chunks` and `windows` | Share the elements of the source. |
| `partition` and `zip` | Work over `Pair[A, B]`. |
| `fill`, `swap`, `rotate`, `insert` and `remove` | Work in place. |

They chain as calls on the slice: `xs.sort()` and `words.map(fn(w) w.len).sum()`.

## std/os

### Operating system queries

These functions query the operating system:

- `getcwd`
- `chdir`
- `hostname`
- `uid`
- `gid`
- `euid`
- `egid`
- `ppid`
- `executable`
- `uptime`
- `cpu_count`
- `error_message`
- `error_code`
- `user_name`

| Function | What it does |
| --- | --- |
| `error_message` | The system's message text for an error number. It comes from a `strerror` table on Linux and from `FormatMessageW` on Windows. |
| `error_code` | The error number behind an `io.Error`. |

### Operating system accounts

These account functions read `/etc/passwd` and `/etc/group`. On Windows they return `none`, or an empty slice:

- `lookup_user` and `lookup_user_name`
- `lookup_group` and `lookup_group_name`
- `supplementary_groups`, which returns the groups that list a login name

They build on `parse_passwd` and `parse_group`. Those two skip blank lines, comments and malformed lines.

`lookup_shadow` reads a user's `Shadow` entry from `/etc/shadow`, which needs root. It builds on `parse_shadow`. `shadow_usable` refuses a locked or empty hash and an expired password or account.

### Operating system resource limits

`getrlimit` and `setrlimit` take a `Resource` and an `Rlimit`:

| Type | Holds |
| --- | --- |
| `Resource` | The sixteen Linux `RLIMIT_` resources. |
| `Rlimit` | `soft` and `hard` values where `none` is unlimited. |

They use `prlimit64` and fail with `Unsupported` on Windows.

### Operating system cgroup limits

`cgroup_limits` gives the `CgroupLimits` of the process. It has `cpu`, `memory_max`, `memory_high` and `memory_current`. `cpu` is a `CpuLimit` of `quota`, `period` and `cpus`. Here `none` is no limit. A process outside a cgroup v2 hierarchy fails with `Unsupported`.

- On Linux it finds the group with `locate_cgroup`. It uses the `0::` line of `/proc/self/cgroup` and the `cgroup2` mount that `parse_mountinfo` reads from `/proc/self/mountinfo`. `parse_mountinfo` decodes `\040`-style escapes and a mount root that is not `/`.
- Then, on Linux, `cgroup_limits_of` reads `cpu.max`, `memory.max` and `memory.high` from the nearest group that sets a limit. It walks up to the mount's top group and passes over a missing file or `max`.
- On Linux it reads `memory.current` from the group itself.
- On Linux `parse_cpu_max` and `parse_memory_limit` reject other text as `Malformed`.
- On Windows the same call reads the job object of the process. A hard CPU rate cap becomes `cpu`. The smaller of the process and job memory limits becomes `memory_max`. A process in no job fails with `Unsupported`.

### Operating system environment

`env`, `environment`, `process.find` and the environment that `process.run` passes on all see the changes of `set_env` and `unset_env`.

### Operating system directories

These functions return directories:

- `home_dir`
- `cache_dir`
- `config_dir`
- `data_dir`
- `state_dir`
- `temp_dir_path`

The XDG variables apply when they are absolute. Otherwise the directory goes under `$HOME`.

### Operating system process state

- `args` and `environment` return the argument and environment vectors that the program started with.
- `env` returns a `str?`.
- `umask` sets the creation mask and returns the previous one.
- `pid` returns the process id and `exit` ends the process.

## std/stdio

For `browser/wasm32` the host supplies the streams through `low.read` and `low.write`. `exit` ends the run through `low.halt`. So a browser program reads input and sets its exit status without `std/os`.

## std/os/signal

`Signal` is the one signal vocabulary of `std/process`. It comes with `number`, `name`, `from_number` and `catchable`. Its variants are:

- `Hangup`
- `Interrupt`
- `Quit`
- `IllegalInstruction`
- `Trap`
- `Abort`
- `BusError`
- `FloatingPoint`
- `Kill`
- `User1`
- `SegmentationFault`
- `User2`
- `Pipe`
- `Alarm`
- `Terminate`
- `Child`
- `Continue`
- `Stop`
- `TerminalStop`
- `TerminalInput`
- `TerminalOutput`
- `UrgentData`
- `CpuLimit`
- `FileSizeLimit`
- `VirtualAlarm`
- `ProfilingAlarm`
- `WindowChange`
- `IoReady`
- `PowerFailure`
- `BadSystemCall`
- `Other(number)` for any other number

| Function | What it does |
| --- | --- |
| `notify` | Returns a droppable `Watch`, with a copyable `WatchHandle`. Its `signals` channel delivers the caught signals. It works with `wait_for`, `wait_timeout`, `wait_any` and `stop`. |

The module also has `ignore`, `reset`, `send` and `raise`. `Kill` and `Stop` cannot be caught and fail with `Invalid`.

## std/os/utmp

An `Entry` is one 384-byte record in glibc's x86-64 layout. It holds these fields:

- the `Kind`
- the process id
- the terminal `line`
- the `id`
- the user
- the host
- the session
- the time
- the address

`encode` and `decode` convert a record. `read_entries` reads a file of them.

| Function | What it does |
| --- | --- |
| `put` | Writes a record to a utmp file in place of the one with the same `id`, as `pututline` does. It does not take glibc's lock. |
| `append` | Adds a record to a wtmp file. |
| `line_of` and `id_of` | Give a terminal's line and the id OpenSSH and `login` use. |

`utmp_path` and `wtmp_path` name the system's files, which only root may write.

## std/process

A `Command` has these settings:

- arguments
- an optional replacement environment
- a working directory
- `Inherit`, `Piped` or `Null` for each standard stream
- an optional new process group
- `windowless`, which starts a Windows console program with no console window

A new process group is a job object on Windows. It ends its child when the parent ends. On Linux this uses `PR_SET_PDEATHSIG` with `SIGKILL`. On Windows it uses `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`.

A `Command` also takes these settings:

- `arg0`, in place of the program's name
- `Stdio.Descriptor(fd)`, which gives a stream one of the parent's descriptors
- `keep`, for descriptors that stay open in the child under their own numbers. On Windows they must be sockets only.
- on Linux, a `Session`: `Same`, `New` or `Terminal`. `Terminal` makes the child's standard input its controlling terminal.
- `Credentials` to run as
- a `root` directory to change into first
- a `program_fd` to execute in place of a path
- a `process_group` to start or join, as a job-control shell places each job. Unlike `group`, it does not end the child with the parent.
- a `foreground` terminal, whose foreground process group becomes the child's group before the program runs
- `ignored` signals, which the child starts with ignored. `Kill` and `Stop` fail with `Invalid`. Windows does nothing with them.

On Windows, a `Session` other than `Same`, `Credentials`, a `root` and a `program_fd` fail with `Unsupported`. A `process_group` there is a job object, and a child with no `foreground` ignores Ctrl-C.

| Function | What it does |
| --- | --- |
| `start` | Returns a droppable `Child`. When released, it kills and reaps an unwaited process and closes its pipes. |
| `run` | Feeds input and collects both outputs. |
| `find` | Searches `PATH`. |

The module also has these functions:

- `start_handle` and `adopt`
- `wait`
- `kill`, which takes a `std/os/signal` `Signal`
- `wait_on`, `wait_exit_on`, `poll_on` and `kill_on` on the shared `ChildHandle`
- `success`, which tells whether an `Exit` is a normal exit with status `0`

An `Exit` is `Exited(code)` or `Signaled(signal)`, and `signal` has the same `Signal` type. `wait_exit_on` waits without reaping, so the process group can still be signalled. `poll_on` does not wait. It returns an `Event`, which is `Ended(exit)`, `Stopped(signal)` or `Continued`, or `none` when nothing changed.

A piped `stdin` closes when `wait_on` or `poll_on` reaps the child. A piped `stdout` or `stderr` closes at the first read that returns `0`. A caller of `start_handle` that stops reading an output before its end closes it, since nothing else does.

## std/perf

On Windows every call fails with `Unsupported`.

| Function | What it does |
| --- | --- |
| `held` | Turns a `process.Command` into one whose process stops itself before it executes the program. |
| `await_held` | Waits for that stop. |
| `release` | Lets it continue. |

So anything opened in between covers the run from its first instruction.

| Function | What it does |
| --- | --- |
| `counter` | Counts a `Source` (`cycles`, `instructions`, `cache_misses`, `branch_misses`, `cpu_clock`, `faults` or `switches`) over the process and everything it starts. |
| `count` | Reads it. |
| `available` | Fails with `Unsupported` or `Denied` when the machine does not count a source for the caller. |
| `sampler` | Takes samples at a `Pace` of `Hertz(n)` or `Events(n)`. |
| `drain` | Passes each `Record`: `Sampled` with a `Hit` (process, time, weight and the instruction addresses innermost first), `Mapped` with the `Mapping` of an executable file, `Forked`, `Executed`, `Lost` and `Other`. |
| `exited` and `usage` | Read the processor time, peak resident memory, page faults and context switches of an ended child before the caller reaps it. |
| `restrict_cpus` | Limits this process and its children to a mask of processors. |

## std/build

The compiler reads them from the source. When you run them as programs, each prints its declaration.

## std/buildinfo

| Constant | Holds |
| --- | --- |
| `revision` | The commit that `HEAD` names in the Git repository that holds the program's project directory. It is empty outside a repository. |
| `time` | The build time in seconds since the Unix epoch. The compiler reads it from `SOURCE_DATE_EPOCH` when that holds an integer. Otherwise it reads the clock. |
| `debug` | `true` in a build of the `debug` configuration, which `low build`, `low run` and `low dev` make by default. It is `false` in a `release` build, which is the default of `low install` and `low test`. |

The compiler writes the constants when the program imports the module. So a program that does not import it reads no repository and does not depend on the time it was built. `low lsp` and `low doc std` see the empty placeholders.

## std/cdp

`std/cdp` drives a headless Chromium through the Chrome DevTools Protocol. It has these functions:

- `launch` starts a headless Chromium with a disposable profile and connects to it. It returns a droppable `Browser` that shuts the Chromium down when released. Its `handle` is the shared `*BrowserHandle`.
- `launch_handle` returns the `*BrowserHandle`. `adopt`, `shutdown_on` and `open_page_on` take it.
- `call` sends a command to the browser or to a session.
- `subscribe` returns a subscription. Each subscription gets every message that is not a command reply, as an event.
- `open_page` opens a page in its own browser context.
- `close_page` disposes of that context.

`Handlers` sees every request of the page, including the requests of cross-site frames and workers.

The module also has `navigate` and `shutdown`.

## std/filepath

On Linux and the browser, `std/filepath` behaves as `std/path`.

On Windows, `\` and `/` both separate path segments, and results use `\`. `clean` and `dir` keep a volume. A volume has one of these forms:

| Volume | Form |
| --- | --- |
| drive | `C:` |
| share | `\\server\share` |
| device | `\\?\C:`, `\\?\UNC\server\share` |

A share, a device path or a drive followed by a separator is absolute. `C:x` and `\x` are not.

`within` tells whether one resolved path is another or lies below it. `file.copy_dir` and `web.static` use it on `file.realpath` results.

`join` adds no separator after a bare drive. It drops the leading separators of later parts, so two parts never form a share.

The volume rules are the private `volume_length` in `volume_windows.low`. `volume_linux.low` and `volume_browser.low` give none.

## std/path

`clean` works on the text alone. It resolves `.` and `..` lexically.

`matches` matches shell globs with `*`, `?`, `[...]` classes (ranges, `!` or `^` negation) and `\` escapes. No wildcard crosses a `/`.

## std/sync

| Type | Functions | Notes |
| --- | --- | --- |
| `WaitGroup` | `add`, `done`, `wait` | |
| `Once` | `run` | |
| `RwLock` | `read_lock`, `read_unlock`, `write_lock`, `write_unlock`, `try_read_lock`, `try_write_lock`, `reading`, `writing` | First in first out and writer-fair. |
| `Semaphore` | `acquire`, `try_acquire`, `release`, `available` | |
| `Cond` | `wait_cond`, `signal`, `broadcast` | |
| `Barrier` | `wait_barrier` | |
| `OnceValue[T]` | | |
| `ErrorGroup[E]` | | Its `go` blocks while `limit` tasks run, and its `join` returns the first error. |

`send_unless` sends on a channel unless a `gone` channel closes first. `ask` sends a command and waits for its reply in the same way. Both reach a green thread that owns the channel and closes `gone` when it ends.

`Mutex` has `lock`, `try_lock`, `unlock` and `locked`. A green thread that finds it locked tries again for about a microsecond and then parks. One that is running can lock it before one that was just woken, and a waiter that has lost it four times makes the next `unlock` hand it to a parked waiter. The other types park at once, and all of them wait on channels.

`lock_thread` and `unlock_thread` pin the calling green thread to its OS thread. This is for C libraries whose state belongs to one thread. The calls nest.

## std/retry

`std/retry` has `delay` and a loop driver. `start` makes the driver. It comes with `next`, which is `reserve` followed by `commit`, and with `at_least`. `run` takes a `Step` (`Done`, `Retry`, `RetryAfter` or `Fatal`) and gives an `Outcome`.

## std/ratelimit

`Window`, a sliding log. `Keyed`, a bounded per-key set of buckets with idle eviction. All take a `clock.Clock`.

## std/singleflight

`Expiring[V]` is a value that refreshes at most once per interval.

## std/parallel

`each`, `chunks`, `try_each` and `map` return when every call has returned. They run on at most `cpus()` green threads, one of them the caller's, so a job may call them again. `cpus()` is 1 for `browser/wasm32`, where the calls run in order.

| Function | Calls | Notes |
| --- | --- | --- |
| `each(count, job)` | `job(i)` for every `i` in `0..count` | Hands out ranges of `count / (32 * cpus())` indices, at least 1. |
| `chunks(count, grain, job)` | `job(start, end)` for every range of `grain` indices | The last range is shorter when `grain` does not divide `count`. Use it for a job as small as one arithmetic step. The job loops over its range itself. |
| `try_each[E](count, job)` | `job(i)` until one returns `some(e)` | Returns the error of the lowest failing index, whichever thread finishes first. Every index below it is called. |
| `map(xs, f)` | `f(x)` for every element | The result has the order of `xs`. |

A job is a closure and may write to an element of a slice it captures, as `map` does. Two calls that write one element, or change one captured variable, race. Use `std/atomic` or `std/sync` there. A panic in a job ends the program.

## std/atomic

Every load is a locked operation, so a loop cannot hoist it.

`Value[T]` swaps a heap pointer under a lock. It has these functions:

- `load_value`
- `store_value`
- `swap_value`
- `update_value`
- `snapshot_value`
- `compare_and_swap_value`, which compares pointer identity

## std/rand

`pcg32`, `pcg64` and `chacha` produce an `Rng` that every function accepts. `chacha` takes a seed of 32 bytes. It produces the keystream of `chacha20_block` from `std/crypto/aead`, which `chacha20_state` computes. `chacha_rng` seeds from entropy. `next32` draws 32 bits.

The distributions are:

- `normal`
- `exponential`
- `gamma`
- `beta`
- `poisson`
- `binomial`
- `geometric`
- `zipf`
- `weighted_pick`
- `cumulative`, with `pick_cumulative`
- `sample`
- `permutation`

Use `std/crypto` for secrets.

## std/csv

`parse` and `parse_with` fail with the line of an unterminated or bare quote. `parse_with` takes a separator. `format`, `format_with` and `append_record` quote only the fields that need it.

## std/dotenv

`parse` and `read` return a map from `NAME=value` lines. They allow these parts:

- `export`
- blank lines
- `#` comments, which are inline after whitespace in unquoted values
- single quotes, taken literally
- double quotes with `\n`, `\t` and `\r` escapes, which may span lines

Errors carry the line.

## std/gpu

`run_on_cpu(job)` takes what `launch(kernel, count, arguments)` gives. It calls the kernel's CPU build once for every index below `count`, through `parallel.each`. It returns when every call has returned. The calls have no order. So a kernel writes only elements that no other invocation reads or writes. An out-of-range access panics, as it does in any function.

`devices()` lists the Vulkan devices that can run kernels, each with its `Kind`. The list is empty on a machine with no Vulkan driver. `open()` opens the device with the first kind in this order, so a graphics card comes before lavapipe:

- `Discrete`
- `Integrated`
- `Virtual`
- `Other`
- `Software`

`open_on(index)` opens the device listed at `index`.

A device qualifies with Vulkan 1.2, the `shaderInt64` feature and a compute queue. `open` enables `shaderFloat64` where the device has it. A kernel that uses `f64` or `exp` fails with `NoFloat64` on a device without it. `using` releases a `Device`. The release waits for the device's queue and then destroys the device.

`run(device, job)` copies every slice into a mapped storage buffer, pushes the job's constants, dispatches once and waits. It then copies the `mut` slices back. It also reads the flag that the module writes when an invocation stops early. `run` then fails with `Faulted(OutOfRange)`, `Faulted(DivideByZero)` or `Faulted(BadAddress)`.

One `run` uses a device at a time. A float `/` or `sqrt` may differ from the CPU in the last places. A result below the smallest normal float may be zero.

A device builds a kernel's pipeline on the first `run` of that kernel. It keeps the pipeline until the program releases the device. It keys the pipeline by the module's address and checks it against a copy of the module's bytes.

The device also keeps the buffers of its last run. The next run takes each buffer that is at least the size it needs and at most twice that size. It creates the other buffers it needs and destroys the rest. The buffers use host memory that the device caches where it has some, because reading back from uncached memory is many times slower. `bench/blur` times two kernels over a 3840 by 2160 image on the CPU and on every device. It runs them with copied slices and with held buffers.

`buffer[T](device, count)` allocates `count` zeroed elements of mapped device memory. It returns a `Buffer[T]`, whose `data` is a `T[]` over them. `T` is `Plain`, because the collector does not scan the memory. A negative `count` panics.

A job can pass `data` as a slice. It can also pass a part of `data` that starts at a multiple of the device's `minStorageBufferOffsetAlignment`. The job then binds that memory on its device instead of a copy. So `run` neither uploads nor downloads it, and the kernel's writes are in `data` when `run` returns. `run` still copies a slice from anywhere else, and the two kinds mix in one job. `run_on_cpu` and another device treat `data` as any slice.

Dropping the `Buffer` or releasing its device frees the memory, as dropping a `file.Mapping` does. A use of `data` after that panics with `invalid memory access`. On a 3840 by 2160 image, `bench/blur` takes 7 ms a round on a GTX 1650 with held buffers. It takes 26 ms with copied slices. On twelve CPU threads it takes 83 ms.

`launch` is a type as well as a function, so a job is a value: `fn pass(mut out: u32[]) -> launch`. A closure cannot capture a `Device`, because a `Device` has a `drop`. So a function that runs jobs takes the device as a parameter. `std/gpu/examples/device.low` runs a kernel over held buffers on a device. Where there is no device, it runs the kernel over slices on the CPU.

A program built for `browser/wasm32` has no device. `devices()` is empty and `open` fails with `NoDevice`. A Linux program that reaches `open` links `libvulkan.so.1`. A Windows program that reaches `open` imports `vulkan-1.dll`. A program that only calls `run_on_cpu` links neither.

The Vulkan bindings are private to the module. `compiler/vkgen` generates them from `compiler/vkgen/registry/compute.list`.

## std/fuzz

A `Target` holds a function that reads one input, the seeds it accepts and the tokens that mean something to it. `run` mutates the seeds and everything under `corpus/` in the session directory. It calls the function on each input. It keeps an input that reaches a coverage slot no earlier input reached. It stops after `Options.runs` inputs or `Options.millis` milliseconds.

Coverage comes from the program itself. `low build -c fuzz` makes every block record that it ran. `instrumented` reports whether the running program was built that way. In any other build, `run` still mutates, but it keeps nothing and reaches little past the first check of the function.

A panic ends the process, so `run` writes each input to the file `running` before the call. A supervising process calls `interrupted` after the fuzzing process ends. `interrupted` gives the input that was running, or `none` when the session finished by itself. `keep_crash` stores that input under `crashes/`, named by its digest.

```low
let target = fuzz.Target { name: "json", run: fn(data: u8[]) { let _ = json.parse(data) catch { _ => return } }, seeds: [bytes("[1]")] }
let report = fuzz.run(target, fuzz.Options { dir: "out/json", millis: 60000 })?
```

## std/flag

The module also has these parts:

- `get`
- `enabled`
- `number`
- the remaining arguments
- `usage`

## std/log

The module writes no timestamps by default, so journald and other collectors add their own. `with_prefix` nests a prefix. A `Logger` also carries:

| Carries | Holds |
| --- | --- |
| attributes | `str_attr`, `int_attr`, `float_attr`, `bool_attr`, `with_attrs`, and the `_with` level forms |
| a `Format` | `Text` (`key=value`, quoting what needs it) or `Json` (one object per line) |
| a `Sink` | a descriptor, an `io.Stream`, a line closure, a `Record` handler, or a `Destination` function that can fail, set with `with_destination` |
| timestamps | optional RFC 3339 timestamps |
| a level | from `parse_level` or the `LOG_LEVEL` variable |

Each record is one `write`, so lines from green threads do not interleave.

When a write or a `Destination` fails, the logger passes the error to `Logger.on_error` (set with `with_error_handler`). By default `on_error` ignores the error.

`std/log/syslog` and `std/log/journald` attach as destinations.

## std/log/syslog

`format` writes a `Message` as `<PRI>1 TIMESTAMP HOSTNAME APP-NAME PROCID MSGID STRUCTURED-DATA MSG`. A `Message` has these parts:

- a `Facility`
- a `Severity`
- an optional timestamp
- a hostname, an app name, a process id and a message id
- structured data, as `Element` and `Param` values
- the text

| Part | Rule |
| --- | --- |
| Timestamp | RFC 3339 UTC. |
| Header fields | Cut to the lengths of section 6 and to printable ASCII. |
| An empty field | Written as `-`. |
| Structured-data values | Escaped as section 6.3.3 says. |
| Text that is not ASCII | The UTF-8 byte order mark comes before it. |

| Function | Does |
| --- | --- |
| `message` | Makes a `Message` from a `log.Record` and puts the attributes in one structured-data element. |
| `severity_of` | Maps a level to a severity. |
| `open` | Returns a droppable `Syslog` for a `Transport`. |

`Transport` values:

| Transport | Notes |
| --- | --- |
| `UnixDatagram` | The default, `/dev/log`. |
| `UnixStream` | |
| `Udp` | RFC 5426. |
| `Tcp` and `Tls` | RFC 6587 and RFC 5425, each message framed by octet counting, which `octet_counted` writes. |

The first `send` makes the connection, and so does the first one after a failure. A failed send returns the error, and the message is lost. Only one send runs at a time, even from many green threads.

The other functions are `send`, `send_record`, `close` and `attach`. `attach` returns a `log.Logger` that sends every record through the `Syslog`.

## std/log/journald

`encode` writes `Field` values as the payload of a datagram:

| Field | Written as |
| --- | --- |
| A field with a value with no newline | `NAME=value` and a newline. |
| A field with a value with a newline | The name, a newline, the length as a 64-bit little-endian integer, the value and a newline. |
| A field whose name is not valid (`valid_name`) | Left out. |

`fields` makes the fields of a `log.Record`:

- `PRIORITY` (`priority_of`)
- `MESSAGE`
- `SYSLOG_IDENTIFIER`
- one field for each attribute, named by `field_name`, so an attribute `code_file` or `code_line` becomes `CODE_FILE` or `CODE_LINE`

`open` returns a droppable `Journal`. It sends to `/run/systemd/journal/socket` by default, over a Unix datagram socket. The first `send` opens the socket, and so does the first `send` after a failure.

An entry that is too large for a datagram goes as a sealed in-memory file, passed with `SCM_RIGHTS`, as the protocol describes. On Windows this fails with `Unsupported`.

The other functions are `send`, `send_record`, `close` and `attach`.

## std/term

| Name | Description |
| --- | --- |
| `enter_raw` | Returns a droppable `Raw` that restores the terminal when it is released. |
| `Key`, `read_key`, `parse_keys` | `read_key` resolves a lone escape after 50 ms. |
| ANSI helpers | `fg`, `bg` with 16, 256 and RGB colours, `bold`, `dim`, `underline`, cursor movement, `clear_screen`, the alternate screen, `strip` and `visible_width`. |
| `colour_enabled` | Follows `NO_COLOR`, `CLICOLOR_FORCE` and `TERM=dumb`. |
| `open_pty` | |

On Windows, `colour_enabled` switches a console to virtual terminal processing, so the escape sequences print as colour.

## std/mime

`sniff` recognises content by its magic bytes or its leading text and falls back to plain text or `application/octet-stream`.

## std/container/lru

All run in constant time over index-linked entries.

## std/archive

`std/archive` cleans every name. It rejects a name that is absolute, contains `..` or NUL, or passes through a symbolic link below the destination. It creates files exclusively and does not follow links. The extractors share these parts:

- `Stamp` and `apply_stamps` for directory times
- `write_from` for file bodies
- `walk` for the sorted tree walk of `create`

The tar and cpio readers share its `Input`, which counts every byte against the total limit.

## std/archive/tar

`std/archive/tar` reads and writes ustar, GNU and pax tar archives. It has these parts:

- a streaming `Reader` with `next`, `read_body`, `read_entry` and `list`, and with limits on header, entry and total size
- a `Writer` with `add_file`, `add_dir`, `add_symlink`, `add_hardlink` and `finish`, which uses pax records for long or non-ASCII names
- gzip through `read_gzip` and `write_gzip`
- `extract`, `extract_gzip`, `create` and `create_gzip` over the filesystem, which strip setuid, setgid and sticky bits

## std/archive/cpio

This module reads and writes `newc`, CRC and odc archives. A `Reader` detects the format of each entry. The `Writer` has `add_file`, `add_dir`, `add_symlink`, `add_links` and `finish`. `extract` and `create` work over the filesystem, and `extract` uses the safe extraction of `std/archive`.

In `newc` and CRC, the last hard link stores the data. The binary format fails with `Unsupported`.

## std/archive/zip

You write an archive with `add_file`, `add_dir`, `add_symlink` and `finish`. `finish` writes zip64 records when a count or size needs them.

`begin_entry` returns an `EntryWriter`. It takes one file entry in pieces through `write_entry`, and `end_entry` completes the entry. The data goes through the streaming raw deflate encoder, or the writer stores it as it arrives. So the writer keeps only the encoder state, a running CRC-32 and the byte counts. A `stream_writer` sink receives the data before the entry ends.

The local header sets general purpose flag bit 3 with the CRC-32 and sizes zero. A data descriptor follows the data. So the writer fixes the descriptor width when the entry begins:

| Condition | Descriptor |
| --- | --- |
| `force_zip64` was called first | 8-byte sizes with a zip64 extra field in the local header. |
| Otherwise | 4-byte sizes and `write_entry` fails with `TooLarge` at `0xFFFFFFFF` bytes. |

While an entry is open `add`, `begin_entry` and `finish` fail with `Invalid`.

`extract` works over the filesystem. Encrypted entries and other methods fail with `Unsupported`.

## std/git

`std/git` reads and writes Git repositories without the `git` program. It has these parts:

- repositories: `open`, `discover` and `init`
- objects from loose files and packs: `read`, `has`, `read_commit`, `read_tree`, `read_tag`, `peel` and `resolve`
- references: `refs`, `read_ref`, `head`, `set_ref` and `set_symbolic_ref`
- object writers: `write_object`, `write_tree`, `write_commit` and `write_tag`
- received packs, which `add_pack` indexes
- configuration: `parse_config` and `user_config`
- `export`, which writes a tree as `git archive` does

A repository is a `.git` directory, a bare directory or a linked worktree. In a linked worktree, the `.git` file names its directory and `commondir` names the shared one. `discover` makes its argument absolute and looks there and in each directory above. The module reads repository format versions 0 and 1 with SHA-1 objects. Another object format or format version fails with `Unsupported`.

The module reads objects from loose files first and then from the packs under `objects/pack`, using version 2 indexes. It reads packs with offset and reference deltas. On a miss, it finds any pack added since the last read. It keeps up to 256 delta bases per repository.

`add_pack` takes a pack as `fetch` receives it. It checks the trailer and resolves every delta. It completes a thin pack by appending the bases that the repository already holds. It then writes the `.pack` and its index under the name of its trailer.

`write_pack` stores each object of a list whole. `missing_objects` lists the objects that a set of wanted commits, trees and tags reaches and that a callback does not have. The module writes loose objects at zlib level 1, through a temporary file and a rename.

`refs` lists loose references and `packed-refs` together, sorted by name. A loose reference wins. The `peeled` value of an annotated tag comes from the `^` line of `packed-refs`, or `refs` computes it. These references belong to the worktree:

- `HEAD`
- references outside `refs/`
- `refs/bisect`, `refs/worktree` and `refs/rewritten`

Every other reference belongs to the shared directory. `resolve` takes a full id or a reference name with an optional `^{kind}` or `^{}` suffix. It has no abbreviated ids and no `~` or `^n` ancestry.

`user_config` reads the system, global and command-line levels as Git does, in this order:

- the system file, unless `GIT_CONFIG_NOSYSTEM` is set
- `GIT_CONFIG_GLOBAL`, or the XDG file and `~/.gitconfig`
- `GIT_CONFIG_COUNT`

The system file is `GIT_CONFIG_SYSTEM`, or `/etc/gitconfig` on Linux. On Windows it is `etc/gitconfig` in the Git for Windows install that holds the `git` on `PATH`. These `git` paths give `<root>/etc/gitconfig`:

- `<root>/cmd/git.exe`
- `<root>/bin/git.exe`
- `<root>/mingw64/bin/git.exe`

The module follows `include.path` up to ten deep. It reads a relative path from the directory of the including file. It ignores `includeIf`.

`export` and `export_entries` read only the `.gitattributes` files of the tree. They do not read `info/attributes` or `core.attributesFile`. They leave out a path that sets `export-ignore`, with everything below it. These attributes rewrite content and fail with `Unsupported`:

- `export-subst`
- `ident`
- `working-tree-encoding`
- `eol=crlf`

So an exported tree always holds the bytes that the commit holds.

`git_test.low` builds random histories with `git fast-import` and writes a pack and a thin pack of them with git. It requires every object, reference and revision to read back as git lists them. Other tests compare written objects with `git fsck` and `git write-tree`, `export` with `git archive`, and configuration with `git config`. They also check `discover`, damaged packs and indexes, and the reference names git accepts. These tests skip when `git` is not available. `testdata/windows/git_system_config.low` lays out Git for Windows installs and checks which system file `user_config` reads for each.

## std/git/remote

The module first rewrites a URL with the longest matching `url.<base>.insteadOf` in `Options.config`. `defaults` reads `Options.config` with `git.user_config`.

| URL | Transport |
| --- | --- |
| `http://`, `https://` | Smart HTTP, with `http.proxy` or the proxy environment variables. After a `401`, the module asks `Options.credentials` once. `defaults` asks `git credential fill`. |
| `ssh://`, `git+ssh://`, `user@host:path` | `std/ssh` runs `git-upload-pack` on the host. `~/.ssh/config` supplies `HostName`, `User`, `Port` and `IdentityFile`. Keys come from the agent and then from the identity files without a passphrase. The host key must be in `~/.ssh/known_hosts` or `/etc/ssh/ssh_known_hosts`. The module refuses a host or path that starts with `-`. |
| `git://` | The Git daemon protocol over TCP. |
| `file://`, a path | The module reads the repository directly, and `fetch` copies the missing objects as one pack. |

The client asks for protocol version 2. It speaks version 0 when the server offers only version 0. `fetch` sends the ids that the references of `r` point to as haves. It indexes the pack with `git.add_pack`. The module does not implement these:

- shallow and partial clones
- push
- `http.extraHeader` and `http.sslCAInfo`
- per-remote settings

TLS checks the server against the system roots.

`http_handler` serves a repository to Git clients over smart HTTP. It answers `GET info/refs?service=git-upload-pack` and `POST git-upload-pack` with protocol version 2 under any path prefix. It answers a fetch with every object that the wanted ids reach but the haves of the client and their root trees do not reach. It stores each object whole.

`remote_test.low` checks pkt-line framing and side-band packets against models, and the parsing of SSH locations, `insteadOf` rules and SSH host configuration. One test runs random fetches over HTTP from `http_handler`, over `git://` from `git daemon`, and from a local path. It also clones from `http_handler` with `git clone`. Every result must follow the source repository. That test skips when `git` is not available.

## std/testing

These assertions render values of any type:

- `equal`
- `not_equal`
- `equal_slice`
- `is_true`
- `is_false`
- `is_some`
- `is_none`
- `contains`
- `contains_item`
- `close_to`
- `unexpected`
- `must`
- `expect_error`

The ten checks from `equal` to `close_to` record a failure and return nothing, so you write each one as a statement. The module also has `table` and `table_of`.

`allocations` calls a function and returns the objects and bytes that the calling green thread allocated while it ran. It counts the garbage-collected heap and regions apart. `allocates` fails the test when the heap count differs from the one you name:

```
fn test_step_allocates_nothing(t: *testing.T) {
    let m = machine()
    testing.allocates(t, 0, fn() step(m))
}
```

| Allocation | Counted |
| --- | --- |
| A `new`, the growth of a slice or map, a string, an interpolation or a closure environment in the call | Yes |
| The same in a function that the call reaches | Yes |
| The environment of the closure you pass | No. It is allocated before the call. |
| An allocation in a green thread that the call spawns | No |
| An allocation in another green thread that runs at the same time | No |
| A green thread's stack, and memory that C allocates | No |

The compiler removes an allocation whose result nothing reads. A release build can therefore count fewer allocations than a debug build, and a test must use what its body builds. A call that is watched allocates each small heap object more slowly, so do not time it.

`run` and `run_with` run each test on its own green thread with a timeout. `-run` filters the tests and `-v` prints each test. `run` exits with status 1 when a test fails. `run_with` returns the number of failed tests and does not exit. A `Settings.timeout_ms` of `0` sets no limit, for a parent process that enforces the timeout. A generated list fills the `file` and `line` that `Test` carries for its function.

| Flag | Effect |
| --- | --- |
| `run` with `-list` | Prints `name`, `file` and `line` separated by tabs for each test. It exits with status 0 without running anything. |
| `run` with `-one <name>` | Runs only the top-level test of that exact name and prints its report without a summary. |

`run` with `-one <name>` exits as follows:

| Result | Status |
| --- | --- |
| The test passed | 0 |
| The test failed | 1 |
| The test was skipped | `skipped_status` (3) |
| No test has that name | 2, after printing `testing: no test named <name>` |

`low test` runs a test program through these two flags, one process per test.

`-inputs <file>` with `-one` creates the file and starts `sys.record_inputs` on it just before the test runs. So the log does not hold the runner's own reads. A file that cannot be created leaves the test running without a log.

The module also has `bench`, `bench_for` and `blackhole`. `golden` rewrites its file when `Settings.update_golden` is set, and `-update` sets it.

The property checks draw their inputs from a generator seeded by the `seed` you pass. A `seed` of `0` picks one from the clock. Each check prints the seed of a failing run:

- `check_property` checks a property and does not shrink the input.
- `check_shrunk` shrinks a failing input with the function you pass.
- `check_ints` draws integers from a range and shrinks them with `shrink_int`.
- `check_commands` applies a sequence of commands to a subject and its model. It shrinks a failing sequence with `shrink_slice`.
- `check_bytes` starts each input from one of the byte strings in `seeds` and makes up to eight random edits. It shrinks a failing input with `shrink_slice`.

`shrink_slice` returns the first half of a slice, its second half, and up to 64 copies that each leave out one element.

## std/arrow

### Arrow arrays and types

An `Array` holds these parts:

- a type
- a length
- a validity bitmap
- value buffers
- children
- a dictionary

It supports these types:

- null and bool
- 8 to 64-bit integers
- float16, float32 and float64
- decimal128
- date, time, timestamp, duration and interval
- binary, utf8 and their large forms
- fixed-size binary
- list, large list and fixed-size list
- struct and map
- dense and sparse union
- dictionary

`Schema` and `Field` carry key and value metadata.

The module does not support these, and reading them fails with `Unsupported`:

- Decimal256
- view types
- run-end encoding
- big-endian data
- the version 4 union layout

### Arrow buffer alignment

Buffers are `u8[]`, so an array in memory is not 64-byte aligned.

| Side | Alignment |
| --- | --- |
| Writer | Aligns the metadata and every body buffer to `WriterOptions.alignment` (8, 16, 32 or 64 bytes, default 8). |
| Reader | Accepts any alignment. |

### Arrow builders and values

These functions build arrays:

- `builder`
- `append_*`
- `child`
- `end_list`
- `end_struct`
- `append_union`
- `finish`

A dictionary builder interns text, bytes and integers. `finish` validates the arrays. `validate` checks offsets, lengths, null counts and type ids of any array.

These functions read values:

- `int_at`
- `uint_at`
- `bool_at`
- `float_at`, which widens half floats to `f64`
- `bytes_at`
- `str_at`
- `decimal_text`
- `list_range`
- `union_slot`
- `dictionary_index`

`diagnostic` prints an array on one line.

### Reading Arrow IPC

These functions read the IPC stream and file formats:

- `stream_reader`
- `stream_bytes`
- `next_batch`
- `read_batches`
- `open_file`
- `open_file_bytes`
- `read_batch`
- `read_file_batches`

They handle the continuation marker, the pre-0.15 framing, dictionary batches and deltas, and LZ4 frame and Zstandard compressed bodies.

### Arrow input limits and errors

| Limit | Applies |
| --- | --- |
| `ReaderOptions` | Caps the metadata and body sizes. |
| Offsets and lengths in the hand-read Flatbuffers metadata | Every one is checked against its buffer. |
| Nesting | Limited to 64 levels. |

Truncated or corrupt input returns an `Error`, and does not panic or loop. These are the `Error` variants:

- `Invalid`
- `Truncated`
- `TooLarge`
- `Unsupported`
- `Mismatch`
- `Io`

### Writing Arrow IPC

These functions write both formats:

- `stream_writer`
- `file_writer`
- `write_batch`
- `close`
- `write_stream`
- `write_file`

Each buffer has a `Compression` of `Uncompressed`, `Lz4` or `Zstd`. The writer stores a buffer that does not shrink as it is.

| Writer | A dictionary whose values changed |
| --- | --- |
| Stream writer | Resends it. |
| File writer | Fails with `Mismatch` because the file format cannot replace one. |

The module reads dictionary deltas but never writes them.

## std/avro

`parse` reads a schema into a `*Schema` graph. It supports these parts of a schema:

- primitives
- records, enums, arrays, maps, unions and fixed
- named references and namespaces
- aliases and defaults
- the logical types decimal, uuid, date, time-millis, time-micros, duration, and the timestamp and local-timestamp types

| Function | Does |
| --- | --- |
| `canonical`, `fingerprint` (CRC-64-AVRO), `fingerprint_sha256` and `fingerprint_md5` | Give the parsing canonical form and its fingerprints. |
| `to_json` | Writes a schema back. |
| `Value` | The dynamic datum, with a logical variant for each logical type. |
| `decode` and `decode_with` | Read binary data. `Options` limit the length, element count and depth that the input may declare. So a hostile length or a zero-byte element count cannot allocate or loop. |
| `encode` | Writes binary data. It fails with `Mismatch` and the path of a value that does not fit. |
| `decode_resolved` and `resolve` | Apply schema resolution: promotion, aliases, defaults, enum defaults and union matching. |
| `serialize[T]`, `deserialize[T]`, `to_value` and `from_value` | Go through `std/serde`. |
| `encode_single`, `decode_single` and `SchemaStore` | Implement single-object encoding. |
| `diagnostic` | Prints a value on one line. |

Object container files:

| Function | Does |
| --- | --- |
| `file_writer` and `open` | Write and read object container files as a stream over `std/io`. The codecs are null, deflate, snappy (with its CRC-32), zstandard, bzip2 and xz. |
| `append` or `write_value` | Add values. |
| `finish` | Closes the last block. |
| `next`, `read_all` or `read_values[T]` | Return the values. |

A writer takes a fixed sync marker for reproducible files. A reader checks the magic, sync markers, block sizes and checksums.

Every decoding failure is an `Error` that carries the byte offset.

## std/parquet

### Reading Parquet files

| Function | Does |
| --- | --- |
| `open_bytes` and `open` | Read the footer into `Metadata` (schema, row groups, column chunks, encodings, statistics, key and value metadata). `open` reads a file by seeking to each column chunk and keeps no file open. |
| `read_row_group`, `read_batches` and `read_column` | Return Arrow arrays. |
| `columns` and `arrow_schema` | Describe the leaf columns and the Arrow schema (`PARQUET:field_id` becomes field metadata, an unknown logical type reads as `null`). |
| `read_rows` | Returns `Value` rows. |
| `diagnostic` | Prints a `Value`. |
| `select_row_groups` | Keeps the row groups whose integer statistics can hold a range. |

A field list projects columns and reads only their chunks.

### Parquet types, encodings and codecs

| Kind | Names |
| --- | --- |
| Physical types | boolean, int32, int64, int96, float, double, byte array and fixed-length byte array |
| Logical types | string, enum, UUID, JSON, BSON, float16, date, integers, decimals, times and timestamps |
| Nested types | Lists (the three-level form and the older repeated forms), maps and structs of any nesting through repetition and definition levels |
| Encodings | PLAIN, the RLE and bit-packed hybrid, PLAIN_DICTIONARY and RLE_DICTIONARY, DELTA_BINARY_PACKED, DELTA_LENGTH_BYTE_ARRAY, DELTA_BYTE_ARRAY, BYTE_STREAM_SPLIT and RLE booleans, in data pages v1 and v2 and dictionary pages |
| Codecs | UNCOMPRESSED, SNAPPY, GZIP, ZSTD, BROTLI, LZ4_RAW and the Hadoop-framed LZ4 (read only) |

### Parquet checks and limits

| Item | Behaviour |
| --- | --- |
| Page CRC | Checked unless `ReaderOptions.verify_checksums` is off. |
| Statistics | Trusted when the file declares a type-defined column order, or for the older fields only on boolean, signed integer and float columns. |
| Encrypted files and LZO | Fail with `Unsupported`. |
| Bloom filters and page indexes | Ignored. |
| `ReaderOptions` | Caps the footer, page and value count. |
| The hand-written Thrift compact reader | Limits nesting and every length. |

Damaged input returns an `Error` and does not panic or loop. The `Error` variants are:

- `Invalid`
- `Truncated`
- `TooLarge`
- `Unsupported`
- `Mismatch`
- `Checksum`
- `Io`

### Writing Parquet files

`write_bytes`, `write` and `write_rows` write a file from Arrow batches or `Value` rows. `WriterOptions` sets:

| Setting | Detail |
| --- | --- |
| Codec and level | SNAPPY by default. The Hadoop LZ4 and LZO are not written. |
| Dictionary encoding | With a fallback to PLAIN when the dictionary page would exceed `dictionary_page_size`. |
| Data page version | 1 or 2. |
| Page size | |
| Rows per row group | |
| Statistics | |
| Page CRCs | |
| Encoding per column | PLAIN, RLE, DELTA_BINARY_PACKED, DELTA_LENGTH_BYTE_ARRAY, DELTA_BYTE_ARRAY, BYTE_STREAM_SPLIT or RLE_DICTIONARY. |

The footer declares type-defined column orders. The statistics hold the minimum, the maximum and the null count. The minimum and maximum exclude NaN and follow unsigned and decimal orders.

The writer does not write these Arrow types (`Unsupported`):

- dates in milliseconds
- times and timestamps in seconds
- durations
- intervals
- unions

A null in a non-nullable field is `Mismatch`.

## std/mongo

`connect` takes a `mongodb://` string. `connect_with` takes an `Options`. Both return a droppable `Client`. Its copyable view is `ClientHandle`.

`database` and `collection` give the handles that these functions take:

- reads: `find`, `find_one`, `aggregate`, `count_documents`, `estimated_document_count` and `distinct`
- writes: `insert_one`, `insert_many`, `update_one`, `update_many`, `replace_one`, `delete_one`, `delete_many`, `find_one_and_delete`, `find_one_and_replace`, `find_one_and_update` and `bulk_write`
- indexes: `create_index`, `create_indexes`, `drop_index` and `list_indexes`
- administration: `create_collection`, `drop_collection`, `drop_database`, `list_collection_names`, `list_database_names` and `run_command`

| Name | Description |
| --- | --- |
| `Cursor` | Reads with `next` and `all`. `close_cursor` releases it. |
| `Session` | Comes from `start_session`. It carries `start_transaction`, `commit_transaction`, `abort_transaction` and `with_transaction`. |
| `text_of`, `int_of`, `document_of` and the other builders | Work on `bson.Field[]`. |
| `get_text`, `get_int` and the other getters | Work on `bson.Field[]`. |
| `Error` | Separates connection, authentication, server (with its error labels), write and write-concern failures. |

## std/big

Parsing and printing work in bases 2 to 36. Printing packs the limbs into 64-bit words. It then divides them by the largest power of the base below 2^64, using a precomputed reciprocal.

- `add`, `sub`, `mul` (Karatsuba), `divmod`, `divmod_floor`, `divmod_euclid`, `pow`, `modpow` (Montgomery for odd moduli), `mod_inverse`, `gcd`, `lcm`, `isqrt`.
- Shifts and bitwise operators with two's complement semantics.
- `is_probable_prime`, `next_prime`, `random_below`, `to_f64`, `from_bytes` and `to_bytes`.

Division by zero is an error. The operations are not constant time.

## std/redis

`std/redis` is a Redis client for RESP2 and RESP3 over TCP or TLS. It has these parts:

- a droppable `Client` with a `ClientHandle`
- `connect`, with AUTH, SELECT and HELLO 3
- `command`
- typed helpers for strings, hashes, lists, sets and sorted sets, and `publish`
- pipelining and `transaction`
- pub/sub through a channel that works in `select`
- command timeouts
- limits on bulk size and nesting

## std/kafka

`std/kafka` has these parts:

- a `Client` that green threads share and `close` ends
- `connect`, with bootstrap addresses, `ApiVersions` negotiation, and SASL PLAIN, SCRAM-SHA-256 and SCRAM-SHA-512
- one connection per broker that the metadata names

A call fails with `Unsupported` when the range of the broker lacks the version that the client speaks. So a broker without `CreateTopics` still serves `produce` and `fetch`.

| Function | Does |
| --- | --- |
| `metadata`, `list_topics`, `create_topic` and `delete_topic` | Manage topics. |
| `produce` | Appends one record batch of format 2 with `acks`. It supports gzip, Snappy, LZ4 (independent blocks, which brokers require) and Zstandard compression. |
| `send` | Places one record with `partition_for`. For a key it uses the murmur2 placement of the Java client. Without a key it places records in turn. |
| `fetch` | Reads from an offset and checks the CRC-32C of every batch. It drops the records below the offset. It gives the offset to fetch next, across marker batches and compacted batches. |
| `list_offsets` | Finds `earliest`, `latest` or the offset of a time. |
| `encode_batch` and `decode_batches` | Expose the record batch codec. |

The client retries a request up to `Options.retries` times after a leader change, a lost connection or another retriable broker code. It refreshes the metadata first. A closed client fails with `Closed` without retrying.

Consumer groups:

| Function | Does |
| --- | --- |
| `subscribe` | Joins a consumer group through its own connection to the coordinator. It divides the partitions with the range assignor of the Java client. It resumes committed offsets or follows `Reset`. |
| `poll` | Sends heartbeats, rejoins after a rebalance or an expired session, follows leader changes and returns `Message`s. |
| `commit`, `seek`, `position`, `assignment` and `unsubscribe` | Complete the consumer API. |
| `ConsumerOptions.auto_commit_interval` | Makes `poll` commit. |

The module does not provide these:

- transactions and the idempotent producer
- the cooperative and sticky assignors
- static membership
- the new consumer group protocol (KIP-848)
- background batching of `produce`

## std/nats

`std/nats` is a NATS client over TCP or TLS. It has these parts:

- a droppable `Client` with a `ClientHandle`
- `connect`, which takes a token, a user and password, or an NKey seed that signs the server nonce
- the TLS upgrade when the server sends `tls_required`
- `connect_tls` for a server that handshakes first
- `connect_stream`
- `publish`, and `publish_with` for a reply subject and headers
- `subscribe` and `queue_subscribe`, which deliver through a channel that works in `select`
- `unsubscribe` and `unsubscribe_after`
- `request`, which uses one shared inbox and has a timeout and `NoResponders`
- `flush` and `drain`
- answers to the server `PING`, and a client ping interval with a limit on missed pongs
- subject and header validation, `max_payload` enforcement, and limits on control lines and message size

The module does not include these features:

- reconnection with server lists
- JetStream
- key/value and object stores
- the WebSocket transport
- JWT credential files

## std/mqtt

It has a droppable `Client` with a copyable `ClientHandle`.

| Function | Does |
| --- | --- |
| `connect`, `connect_tls` and `connect_stream` | Take an `Options` that sets the version, credentials, will, session, keep alive, `receive_maximum`, `max_packet_size` and topic aliases. |
| `publish` and `publish_async` with `wait_publication` | Run QoS 0, 1 and 2 in both directions. |
| `subscribe`, `subscribe_with` and `unsubscribe` | Take `Filter`s with the MQTT 5 options. |
| `reconnect` | Resumes a session that outlives the connection (`clean_start` false in MQTT 3.1.1, a session expiry above 0 in MQTT 5). It resends unacknowledged publishes with dup. When there is no session to resume, it completes them with `SessionLost`. |
| `encode`, `decode` and `read_packet` | Expose the codec. |
| `valid_topic_name`, `valid_filter` and `matches` | Validate and match topics. |
| `close_client` | Closes the connection when you call it. Calling it again is harmless, from `Client` and from `ClientHandle`. |

Incoming messages arrive on a channel that you can use in `select`. While the channel is full, it holds back the reads of the connection. The end of a connection arrives on `disconnected`.

The client supports MQTT 5 properties, server DISCONNECT and AUTH through an `Options.authenticate` callback. When the broker of a connection stops reading, the connection ends through `Options.timeout` or the keep alive.

The module does not provide WebSocket, automatic reconnect loops or client-initiated re-authentication.

## std/amqp

`std/amqp` has a droppable `Connection`. `connect`, `connect_tls` and `connect_stream` make it. They take an `Options` that picks:

- the PLAIN, AMQPLAIN or EXTERNAL mechanism
- virtual host
- connection name
- `heartbeat`: the client sends a heartbeat at half the interval, and the connection ends after two silent intervals
- `frame_max`
- `channel_max`
- timeouts
- the consumer buffer

| Function | Does |
| --- | --- |
| `open_channel` | Gives a `Channel` that green threads share. Calls on it run one after another. The client writes a publish whole. Any thread can settle a delivery. |
| `declare_exchange`, `declare_queue`, `bind_queue`, `bind_exchange`, `purge_queue` and their deletes | Take option structs. |
| `publish` | Splits the body to the agreed frame size. It takes the properties, `mandatory` and `immediate`. Returned messages arrive on `Channel.returns`. |
| `confirm_mode`, `wait_confirm`, `wait_confirms` and `publish_confirmed` | Track publisher confirms by sequence number. |
| `Nacked` | Reports `basic.nack`. |
| `consume` | Gives a `Consumer`. You can use its `deliveries` channel in `select`. While the channel is full, it holds back the connection's reads. |
| `get`, `ack`, `ack_through`, `nack`, `nack_through`, `reject`, `recover`, `qos` and the `tx_` calls | Cover the rest of the `basic` and `tx` classes. |
| `encode_method`, `decode_method`, `encode_frame`, `read_frame`, `encode_header` and `encode_fields` | Expose the codec. |

| Event | Result |
| --- | --- |
| A `connection.close` or `channel.close` from the broker | Ends the pending call with `ConnectionClosed` or `ChannelClosed` and its code. |
| `basic.cancel` from the broker | Closes the consumer's `deliveries`. |
| `channel.flow` | The client answers it. `flowing` shows the state. |
| RabbitMQ's `connection.blocked` and `connection.unblocked` | Arrive on `Connection.notices` and through `blocked`. |

The module does not provide reconnecting or topology recovery.

## std/smtp

`std/smtp` is an SMTP client. It has these parts:

- `connect`, `connect_starttls` and `connect_tls`
- EHLO extensions
- AUTH with PLAIN, LOGIN, XOAUTH2 and CRAM-MD5, where the client refuses plaintext authentication unless `insecure_auth` is set
- `send`, with a result for each recipient
- dot-stuffing
- pipelining, when the server advertises it
- errors that separate 4xx from 5xx

## std/template

`std/template` is a text template engine. It has these parts:

- `{{ expr }}`, `if`, `for`, `include`, `block` and `extends`
- `let` and trim markers
- filters, both built in and registered
- HTML autoescaping
- depth and output limits
- errors with line and column

A `Set` is read-only while rendering, so green threads can share it.

## std/multipart

`std/multipart` has these parts:

- a streaming `Reader` with limits and a spill sink for large parts
- RFC 2231 and 5987 parameters
- `Writer` (`write_field`, `write_file` and `write_form_part`)
- `Form`

`std/http` reads and writes multipart bodies with `multipart_reader`, `multipart_form`, `set_multipart` and `with_multipart`.

## std/base64

These functions fix the alphabet and padding:

- `encode`, `encode_unpadded` and `encode_url`
- `decode`, `decode_unpadded` and `decode_url`

Every decoder rejects non-zero trailing bits and a byte outside the alphabet.
