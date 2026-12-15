///|
#external
priv type HostResult

///|
extern "js" fn host_read(path : String) -> HostResult =
  #| (path) => {
  #|   const fs = require("node:fs");
  #|   const maxBytesLength = 0x7fffffffn;
  #|   const readChunkSize = 1024 * 1024;
  #|   const statOptions = { bigint: true };
  #|   try {
  #|     const fd = fs.openSync(path, fs.constants.O_RDONLY | (fs.constants.O_NONBLOCK ?? 0));
  #|     try {
  #|       const before = fs.fstatSync(fd, statOptions);
  #|       if (!before.isFile()) throw new Error("expected a regular file");
  #|       if (before.size > maxBytesLength) throw new Error("file exceeds the MoonBit Bytes limit");
  #|       const bytes = new Uint8Array(Number(before.size));
  #|       for (let offset = 0; offset < bytes.length;) {
  #|         const length = Math.min(readChunkSize, bytes.length - offset);
  #|         const count = fs.readSync(fd, bytes, offset, length, offset);
  #|         if (count === 0) throw new Error("input changed while reading: premature end of file");
  #|         offset += count;
  #|       }
  #|       // Virtual files can report zero length despite having readable content.
  #|       if (bytes.length === 0 && fs.readSync(fd, new Uint8Array(1), 0, 1, 0) !== 0) {
  #|         throw new Error("readable data beyond reported empty file size");
  #|       }
  #|       const after = fs.fstatSync(fd, statOptions);
  #|       if (before.size !== after.size || before.mtimeNs !== after.mtimeNs || before.ctimeNs !== after.ctimeNs) {
  #|         throw new Error("input changed while reading: size or timestamps differed");
  #|       }
  #|       return { bytes };
  #|     } finally {
  #|       fs.closeSync(fd);
  #|     }
  #|   } catch (error) {
  #|     return { error: error.message };
  #|   }
  #| }

///|
// Node's default UTF-8 decoding aliases invalid names to genuine U+FFFD names.
extern "js" fn decode_path(bytes : Bytes) -> String =
  #| (bytes) => {
  #|   if (!require("node:buffer").isUtf8(bytes)) {
  #|     throw new Error("Path is not valid UTF-8 (hex: " + bytes.toString("hex") + ")");
  #|   }
  #|   return bytes.toString("utf8");
  #| }

///|
// Let the OS resolve symlinks before ".." in scan and publication paths.
extern "js" fn host_directory(
  path : String,
  decode : (Bytes) -> String,
) -> HostResult =
  #| (path, decode) => {
  #|   const fs = require("node:fs");
  #|   const { join } = require("node:path");
  #|   try {
  #|     const directory = decode(fs.realpathSync.native(path, { encoding: "buffer" }));
  #|     const entries = fs.readdirSync(directory, { withFileTypes: true, encoding: "buffer" });
  #|     return { paths: entries.filter(entry => entry.isFile()).map(entry => join(directory, decode(entry.name))) };
  #|   } catch (error) {
  #|     return { error: error.message };
  #|   }
  #| }

///|
// Link a fully written file into its final name. An existing file, symlink,
// or hard link at that name makes publication fail without replacement.
extern "js" fn host_write_new(
  path : String,
  data : Bytes,
  start : Int32,
  length : Int32,
  decode : (Bytes) -> String,
) -> HostResult =
  #| (path, data, start, length, decode) => {
  #|   const fs = require("node:fs");
  #|   const { basename, dirname, join } = require("node:path");
  #|   let directory;
  #|   let stagingPath;
  #|   let failure;
  #|   const cleanupErrors = [];
  #|   try {
  #|     const name = basename(path);
  #|     const trailingSeparator = path.endsWith("/") || (process.platform === "win32" && path.endsWith("\\"));
  #|     if (!name || name === "." || name === ".." || trailingSeparator) throw new Error("expected an output filename");
  #|     const parent = decode(fs.realpathSync.native(dirname(path), { encoding: "buffer" }));
  #|     const destination = join(parent, name);
  #|     directory = fs.mkdtempSync(join(parent, ".moonsauce-"));
  #|     stagingPath = join(directory, "output");
  #|     fs.writeFileSync(stagingPath, data.subarray(start, start + length), {
  #|       flag: "wx", mode: 0o600, flush: true,
  #|     });
  #|     fs.linkSync(stagingPath, destination);
  #|   } catch (error) {
  #|     failure = error.code === "EEXIST" ? "destination already exists" : error.message;
  #|   } finally {
  #|     if (stagingPath !== undefined) {
  #|       try { fs.unlinkSync(stagingPath); } catch (error) {
  #|         if (error.code !== "ENOENT") cleanupErrors.push(error.message);
  #|       }
  #|     }
  #|     if (directory !== undefined) {
  #|       try { fs.rmdirSync(directory); } catch (error) { cleanupErrors.push(error.message); }
  #|     }
  #|   }
  #|   const warning = cleanupErrors.length ? "staging cleanup failed: " + cleanupErrors.join("; ") : "";
  #|   return { error: failure, warning };
  #| }

///|
extern "js" fn host_bytes(result : HostResult) -> Bytes =
  #| (result) => result.bytes

///|
extern "js" fn host_paths(result : HostResult) -> FixedArray[String] =
  #| (result) => result.paths

///|
extern "js" fn host_error(result : HostResult) -> String =
  #| (result) => result.error ?? ""

///|
extern "js" fn host_warning(result : HostResult) -> String =
  #| (result) => result.warning ?? ""

///|
extern "js" fn stderr(message : String) -> Unit =
  #| (message) => { process.stderr.write(message + "\n"); }

///|
extern "js" fn set_exit_code(code : Int32) -> Unit =
  #| (code) => { process.exitCode = code; }

///|
fn check_host_result(result : HostResult, path : String) -> Unit raise CliError {
  let warning = host_warning(result)
  if warning != "" {
    stderr(escape_display("warning: \{path}: \{warning}"))
  }
  let error = host_error(result)
  if error != "" {
    raise Io(path, error)
  }
}

///|
fn read_file(path : String) -> Bytes raise CliError {
  let result = host_read(path)
  check_host_result(result, path)
  host_bytes(result)
}

///|
fn list_files(path : String) -> FixedArray[String] raise CliError {
  let result = host_directory(path, decode_path)
  check_host_result(result, path)
  host_paths(result)
}

///|
fn write_new_file(path : String, data : BytesView) -> Unit raise CliError {
  check_host_result(
    host_write_new(
      path,
      data.data(),
      data.start_offset(),
      data.length(),
      decode_path,
    ),
    path,
  )
}
