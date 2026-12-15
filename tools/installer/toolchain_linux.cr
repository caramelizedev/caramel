require "json"
require "file_utils"
require "random/secure"

# Caramel's toolchain installer for Linux: the same contract as
# install_toolchain.swift on macOS (ADR 0001), with mise installing the
# official Crystal archive as the compiler. It runs before any Caramel
# toolchain exists, so it is built by that archive's compiler alone and links
# no library beyond libc and the collector: checksums come from sha256sum,
# downloads from curl, and nothing here uses Regex.
module Caramel::ToolchainInstaller
  class Error < Exception
  end

  RECEIPT_NAME    = ".caramel-toolchain.json"
  RECEIPT_FORMAT  = 1
  CRYSTAL_RELEASE = "1.22.3-1"
  CRYSTAL         = "data/installs/http-crystal/#{CRYSTAL_RELEASE}"
  COREDNS_LIMIT   = 128 * 1024 * 1024

  {% if flag?(:x86_64) %}
    LOCK_PLATFORM = "linux-x64"
    LATTE_TOOLS   = "latte-linux-amd64.json"
  {% elsif flag?(:aarch64) %}
    LOCK_PLATFORM = "linux-arm64"
    LATTE_TOOLS   = "latte-linux-arm64.json"
  {% else %}
    {% raise "Caramel's toolchain supports x86_64 and aarch64 Linux" %}
  {% end %}

  # The mise release pinned in tools/toolchain/mise-linux.sha256, which the
  # bootstrap reads too, so the pin lives in one place.
  {% begin %}
    {% pin = nil %}
    {% suffix = flag?(:x86_64) ? "-linux-x64" : "-linux-arm64" %}
    {% for line in read_file("#{__DIR__}/../toolchain/mise-linux.sha256").lines %}
      {% fields = line.split("  ") %}
      {% if fields.size == 2 && fields[1].ends_with?(suffix) %}
        {% pin = fields %}
      {% end %}
    {% end %}
    {% raise "mise-linux.sha256 pins no mise#{suffix.id}" unless pin %}
    MISE_SHA = {{ pin[0] }}
    MISE_URL = "https://github.com/jdx/mise/releases/download/" \
               "{{ pin[1].split("-")[1].id }}/{{ pin[1].id }}"
  {% end %}

  # The files whose hashes the receipt records. A shared library is named by
  # the file its soname link points at, since a link is not hashed.
  CRITICAL = [
    "bin/mise",
    "#{CRYSTAL}/bin/crystal",
    "#{CRYSTAL}/bin/shards",
    "#{CRYSTAL}/lib/crystal/libgc.a",
    "data/installs/aqua-caddyserver-caddy/2.11.9/caddy",
    "data/installs/conda-postgresql/19.0/bin/postgres",
    "data/installs/conda-postgresql/19.0/bin/initdb",
    "data/installs/conda-postgresql/19.0/bin/pg_ctl",
    "data/installs/conda-postgresql/19.0/bin/psql",
    "data/installs/conda-postgresql/19.0/bin/pg_upgrade",
    "data/installs/conda-postgresql/18.7/bin/postgres",
    "data/installs/conda-postgresql/18.7/bin/pg_ctl",
    "data/installs/conda-postgresql/18.7/bin/pg_controldata",
    "data/installs/conda-openssl/3.6.5/bin/openssl",
    "data/installs/conda-openssl/3.6.5/lib/libssl.so.3",
    "data/installs/conda-openssl/3.6.5/lib/libcrypto.so.3",
    "data/installs/conda-gmp/6.3.0/lib/libgmp.so.10.5.0",
    "data/installs/conda-pkgconf/3.0.7/bin/pkgconf",
    "data/installs/conda-pcre2/10.47/lib/libpcre2-8.so.0.15.0",
    "data/installs/conda-yaml/0.2.5/lib/libyaml-0.so.2.0.9",
    "data/installs/conda-zlib/1.3.1/lib/libz.so.1.3.1",
    "data/installs/github-coredns-coredns/1.15.0/coredns",
  ]

  ALIASES = {
    "bin/shards"     => "../#{CRYSTAL}/bin/shards",
    "bin/pkg-config" => "../data/installs/conda-pkgconf/3.0.7/bin/pkgconf",
  }

  OWNED_DIRECTORIES = {
    "MISE_DATA_DIR"          => "data",
    "MISE_CACHE_DIR"         => "cache",
    "MISE_STATE_DIR"         => "state",
    "MISE_CONFIG_DIR"        => "config",
    "MISE_SYSTEM_CONFIG_DIR" => "system-config",
    "MISE_SYSTEM_DATA_DIR"   => "system-data",
    "XDG_CACHE_HOME"         => "xdg-cache",
    "XDG_CONFIG_HOME"        => "xdg-config",
    "XDG_DATA_HOME"          => "xdg-data",
    "XDG_STATE_HOME"         => "xdg-state",
    "MAMBA_ROOT_PREFIX"      => "mamba",
    "CRYSTAL_CACHE_DIR"      => "crystal-cache",
  }

  PREPARED_DIRECTORIES = %w[
    bin data cache state config system-config system-data xdg-cache xdg-config
    xdg-data xdg-state mamba crystal-cache data/installs project launchers
  ]

  # Where every library a native tool loads must come from: the toolchain
  # itself or the system's own library directories.
  SYSTEM_LIBRARIES = %w[/lib/ /lib64/ /usr/lib/ /usr/lib64/]

  COMPILER_ENTRY = <<-SH
    #!/bin/sh
    ROOT=$(CDPATH= cd -- "$(dirname -- "$(readlink -f -- "$0")")/.." && pwd -P) || exit 1
    export CARAMEL_TOOLCHAIN_ROOT="$ROOT"
    exec "$ROOT/launchers/crystal" "$@"

    SH

  # The release's compiler and Shards launchers. Every toolchain holds a
  # copy, but they are not part of its identity: a release that changes only
  # them reuses the toolchain and writes its own launchers over the old ones.
  def self.launcher?(name : String) : Bool
    name.starts_with?("launchers/")
  end

  def self.uid : UInt32
    LibC.getuid.to_u32
  end

  def self.info(path : String) : File::Info?
    File.info?(path, follow_symlinks: false)
  end

  def self.link?(path : String) : Bool
    info(path).try(&.symlink?) || false
  end

  def self.require_owned_directory(path : String) : Nil
    found = info(path)
    return if found && found.directory? && found.owner_id.to_u32 == uid
    raise Error.new("expected an owned directory (no symlink): #{path}")
  end

  def self.require_owned_file(path : String) : Nil
    found = info(path)
    return if found && found.file? && found.owner_id.to_u32 == uid
    raise Error.new("expected an owned regular file (no symlink): #{path}")
  end

  # Creates each missing component of *relative* under *root*, private, and
  # refuses any component that is a link or belongs to someone else.
  def self.directory(root : String, relative : String) : Nil
    current = root
    relative.split('/', remove_empty: true).each do |component|
      current = File.join(current, component)
      begin
        Dir.mkdir(current, 0o700) unless info(current)
      rescue File::AlreadyExistsError
      end
      require_owned_directory(current)
    end
  end

  # A new private directory in *parent*, named *prefix* and random letters.
  def self.temporary_directory(parent : String, prefix : String) : String
    loop do
      candidate = File.join(parent, prefix + Random::Secure.hex(6))
      Dir.mkdir(candidate, 0o700)
      return candidate
    rescue File::AlreadyExistsError
    end
  end

  # A receipt's map of file names to digests, without the launchers.
  def self.digests(value : JSON::Any?) : Hash(String, String)?
    hash = value.try(&.as_h?) || return
    hash.reject { |name, _| launcher?(name) }.transform_values { |item| item.as_s? || "" }
  end

  def self.atomic_write(data : String | Bytes, path : String, mode : Int32 = 0o600) : Nil
    directory = File.dirname(path)
    File.tempfile(".install-", dir: directory) do |file|
      file.write(data.is_a?(String) ? data.to_slice : data)
      file.fsync
      file.chmod(mode)
      File.rename(file.path, path)
    rescue ex
      File.delete?(file.path)
      raise ex
    end
  end

  def self.file_sha256(path : String) : String
    sha256sum(["--", path], Process::Redirect::Close, path)
  end

  def self.data_sha256(data : String) : String
    sha256sum([] of String, IO::Memory.new(data), "data")
  end

  private def self.sha256sum(args : Array(String), input, what : String) : String
    output = IO::Memory.new
    error = IO::Memory.new
    status = Process.run("sha256sum", args, input: input, output: output, error: error)
    hex = output.to_s[0, 64]? || ""
    return hex if status.success? && hex.size == 64 && hex.each_char.all?(&.hex?)
    raise Error.new("cannot compute the SHA-256 of #{what}: #{error.to_s.strip}")
  end

  # Sorted keys, two-space indentation and a final newline.
  def self.canonical_json(value) : String
    sorted(JSON.parse(value.to_json)).to_pretty_json + "\n"
  end

  private def self.sorted(value : JSON::Any) : JSON::Any
    if hash = value.as_h?
      JSON::Any.new(hash.keys.sort!.to_h { |key| {key, sorted(hash[key])} })
    elsif array = value.as_a?
      JSON::Any.new(array.map { |item| sorted(item) })
    else
      value
    end
  end

  record Result, status : Int32, stdout : String, stderr : String

  def self.capture(argv : Array(String), cwd : String, env : Hash(String, String)) : Result
    output = IO::Memory.new
    error = IO::Memory.new
    status = Process.run(argv[0], argv[1..], chdir: cwd, env: env, clear_env: true,
      input: Process::Redirect::Close, output: output, error: error)
    Result.new(status.exit_code? || 1, output.to_s, error.to_s)
  rescue ex : File::Error | IO::Error
    raise Error.new("cannot run #{argv[0]}: #{ex.message}")
  end

  def self.checked(argv : Array(String), cwd : String, env : Hash(String, String),
                   forward : Bool = false) : Result
    if forward
      status = Process.run(argv[0], argv[1..], chdir: cwd, env: env, clear_env: true,
        input: Process::Redirect::Close, output: STDOUT, error: STDERR)
      return Result.new(0, "", "") if status.success?
      raise Error.new("Command #{argv} returned non-zero exit status #{status.exit_code? || 1}.")
    end
    result = capture(argv, cwd, env)
    return result if result.status == 0
    raise Error.new("Command #{argv} returned non-zero exit status #{result.status}.")
  end

  def self.download(url : String, path : String) : Nil
    command = ["--fail", "--silent", "--show-error", "--location", "--proto", "=https",
               "--proto-redir", "=https", "--connect-timeout", "15", "--max-time", "600",
               "--retry", "2", "--output", path, url]
    error = IO::Memory.new
    status = Process.run("curl", command, output: Process::Redirect::Close, error: error)
    raise Error.new(error.to_s.strip) unless status.success?
  end

  def self.provider_environment(root : String,
                                inherited : Hash(String, String) | ENV.class) : Hash(String, String)
    env = {} of String => String
    %w[HOME USER LOGNAME TMPDIR HTTPS_PROXY https_proxy NO_PROXY no_proxy
      SSL_CERT_FILE].each do |key|
      inherited[key]?.try { |value| env[key] = value }
    end
    env.merge!({
      "PATH"                                  => "#{root}/bin:/usr/bin:/bin:/usr/sbin:/sbin",
      "LANG"                                  => "C.UTF-8",
      "TERM"                                  => "dumb",
      "MISE_COLOR"                            => "0",
      "MISE_AUTO_ENV"                         => "0",
      "MISE_ENV_CONF_D"                       => "0",
      "MISE_OVERRIDE_TOOL_VERSIONS_FILENAMES" => "none",
      "MISE_OVERRIDE_CONFIG_FILENAMES"        => "caramel-toolchain.toml",
      "MISE_CEILING_PATHS"                    => root,
      "MISE_ENV"                              => "",
      "MISE_NO_ENV"                           => "1",
      "MISE_NO_HOOKS"                         => "1",
      "MISE_NETRC"                            => "0",
      "MISE_AUTO_INSTALL"                     => "0",
      "MISE_PARANOID"                         => "1",
      "MISE_LOCKFILE_PLATFORMS"               => LOCK_PLATFORM,
      "MISE_HTTP_TIMEOUT"                     => "30s",
      "MISE_HTTP_DOWNLOAD_TIMEOUT"            => "3m",
      "MISE_HTTP_RETRIES"                     => "1",
      "MISE_GLOBAL_CONFIG_FILE"               => File.join(root, "config/empty.toml"),
      "MISE_SYSTEM_CONFIG_FILE"               => File.join(root, "system-config/empty.toml"),
    })
    OWNED_DIRECTORIES.each do |variable, relative|
      directory(root, relative)
      env[variable] = File.join(root, relative)
    end
    %w[config/empty.toml system-config/empty.toml].each do |relative|
      file = File.join(root, relative)
      info(file) ? require_owned_file(file) : atomic_write("", file)
    end
    env
  end

  # The libraries ldd reports for one native tool: none for a static
  # binary, and an error for one it cannot find or that lies outside the
  # toolchain and the system's library directories.
  def self.linked_libraries(ldd : String, root : String, command : String) : Array(String)
    real_root = File.realpath(root) + "/"
    libraries = Set(String).new
    ldd.each_line do |raw|
      line = raw.strip
      next if line.empty?
      return [] of String if line.includes?("statically linked") ||
                             line.includes?("not a dynamic executable")
      if line.includes?("=> not found")
        raise Error.new("#{command} needs a library that is missing: #{line}")
      end
      library = library_path(line) || next
      resolved = File.realpath(library) rescue library
      unless allowed_library?(resolved, real_root)
        raise Error.new("native tool loaded a library outside Caramel or the system: #{resolved}")
      end
      libraries << resolved
    end
    raise Error.new("native library evidence is unavailable: #{command}") if libraries.empty?
    libraries.to_a.sort!
  end

  private def self.allowed_library?(resolved : String, real_root : String) : Bool
    return true if resolved.starts_with?(real_root)
    SYSTEM_LIBRARIES.any? { |prefix| resolved.starts_with?(prefix) }
  end

  private def self.library_path(line : String) : String?
    text = (index = line.index("=> ")) ? line[(index + 3)..] : line
    return unless text.starts_with?('/')
    text.split(" (", 2).first
  end

  # The installing user's Caramel state directory, as Latte finds it.
  def self.caramel_home : String
    home = ENV["CARAMEL_HOME"]?
    return Path[home].expand(home: true).to_s if home && !home.empty?
    Path["~/.local/share/caramel"].expand(home: true).to_s
  end

  # The checkout the installer was built in: bin/install-toolchain-linux.
  def self.repository_root : String
    executable = Process.executable_path
    raise Error.new("could not resolve installer executable") unless executable
    File.dirname(File.dirname(File.realpath(executable)))
  end

  def self.read_pointer(pointer : String) : String?
    found = info(pointer) || return
    unless found.file? && found.owner_id.to_u32 == uid && (found.permissions.value & 0o022) == 0
      raise Error.new("#{pointer} must be a regular file you own that no one else can write")
    end
    root = File.read(pointer).split('\n', 2).first.strip
    return root if root.starts_with?('/')
    raise Error.new("#{pointer} must name an absolute toolchain directory")
  end

  # The lexical absolute form of *supplied*, with its existing part resolved
  # and the root itself not a link.
  def self.canonical_root(supplied : String) : String
    lexical = Path[supplied].expand(home: true).normalize.to_s
    raise Error.new("installation root cannot be a symlink") if link?(lexical)
    ancestor = lexical
    missing = [] of String
    until info(ancestor) || ancestor == "/"
      missing << File.basename(ancestor)
      ancestor = File.dirname(ancestor)
    end
    canonical = File.realpath(ancestor)
    missing.reverse_each { |component| canonical = File.join(canonical, component) }
    canonical
  end
end
