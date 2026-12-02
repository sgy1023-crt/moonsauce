///|
#external
priv type HostResult

///|
extern "js" fn host_read(path : String) -> HostResult =
  #| (path) => {
  #|   const fs = require("node:fs");
  #|   const maxBytesLength = 0x7fffffff;
  #|   try {
  #|     if (!fs.statSync(path).isFile()) throw new Error("expected a regular file");
  #|     const fd = fs.openSync(path, fs.constants.O_RDONLY | (fs.constants.O_NONBLOCK ?? 0));
  #|     try {
  #|       const status = fs.fstatSync(fd);
  #|       if (!status.isFile()) throw new Error("expected a regular file");
  #|       if (status.size > maxBytesLength) throw new Error("file exceeds the MoonBit Bytes limit");
  #|       const buffer = fs.readFileSync(fd);
  #|       if (buffer.length > maxBytesLength) throw new Error("file exceeds the MoonBit Bytes limit");
  #|       return { bytes: new Uint8Array(buffer.buffer, buffer.byteOffset, buffer.byteLength) };
  #|     } finally {
  #|       fs.closeSync(fd);
  #|     }
  #|   } catch (error) {
  #|     return { error: error.message };
  #|   }
  #| }

///|
extern "js" fn host_directory(path : String) -> HostResult =
  #| (path) => {
  #|   const fs = require("node:fs");
  #|   const { join } = require("node:path");
  #|   try {
  #|     const directory = fs.realpathSync(path);
  #|     const entries = fs.readdirSync(directory, { withFileTypes: true });
  #|     return { paths: entries.filter(entry => entry.isFile()).map(entry => join(directory, entry.name)) };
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
) -> HostResult =
  #| (path, data, start, length) => {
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
  #|     const parent = fs.realpathSync(dirname(path));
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
  let result = host_directory(path)
  check_host_result(result, path)
  host_paths(result)
}

///|
fn write_new_file(path : String, data : BytesView) -> Unit raise CliError {
  check_host_result(
    host_write_new(path, data.data(), data.start_offset(), data.length()),
    path,
  )
}
