require "./toolchain_linux"

module Caramel::ToolchainInstaller
  # One toolchain prefix: claimed under its lock, filled, verified and
  # recorded in its receipt, exactly as on macOS.
  class Installation
    getter root : String
    getter payloads : Hash(String, String)
    getter selection : Hash(String, String)
    @lock : File?
    @state = {} of String => JSON::Any

    def initialize(supplied : String, @repository : String)
      @root = ToolchainInstaller.canonical_root(supplied)
      @payloads = Installation.release_payloads(@repository)
      @selection = Installation.identity(@payloads)
    end

    # The authored files this toolchain release installs, read from the checkout.
    def self.release_payloads(repository : String) : Hash(String, String)
      sources = {
        "project/caramel-toolchain.toml" => "tools/toolchain/caramel-toolchain.toml",
        "project/mise.lock"              => "tools/toolchain/mise.lock",
        "project/smoke.cr"               => "tools/toolchain/smoke.cr",
        "project/crystal-linux.sha256"   => "tools/toolchain/crystal-linux.sha256",
        "launchers/crystal"              => "scripts/crystal",
        "launchers/shards"               => "scripts/shards",
        LATTE_TOOLS                      => "tools/#{LATTE_TOOLS}",
      }
      authored = sources.transform_values { |source| File.read(File.join(repository, source)) }
      authored["bin/crystal"] = COMPILER_ENTRY
      authored["config/empty.toml"] = ""
      authored["system-config/empty.toml"] = ""
      authored
    end

    # What identifies a toolchain release: the hashes of its authored files
    # except the launchers.
    def self.identity(payloads : Hash(String, String)) : Hash(String, String)
      payloads.reject { |name, _| ToolchainInstaller.launcher?(name) }
        .transform_values { |data| ToolchainInstaller.data_sha256(data) }
    end

    def path(relative : String) : String
      File.join(@root, relative)
    end

    def claim : Nil
      claim_directory
      @lock = lock_file
      receipt = path(RECEIPT_NAME)
      if ToolchainInstaller.info(receipt)
        check_receipt(receipt)
      else
        @state = JSON.parse({"version" => RECEIPT_FORMAT, "root" => @root,
                             "selection" => @selection, "status" => "installing"}.to_json).as_h
        save
      end
    end

    private def claim_directory : Nil
      if found = ToolchainInstaller.info(@root)
        unless found.directory? && found.owner_id.to_u32 == ToolchainInstaller.uid
          raise Error.new("installation root must be an owned directory")
        end
        children = Dir.children(@root)
        if !children.includes?(RECEIPT_NAME) && children.any? { |child| child != ".install.lock" }
          raise Error.new("refusing a nonempty directory without a Caramel receipt")
        end
        if !children.empty? && (found.permissions.value & 0o077) != 0
          raise Error.new("installation root must be private (mode 0700)")
        end
      else
        Dir.mkdir_p(@root, 0o700)
      end
      File.chmod(@root, 0o700)
    end

    private def lock_file : File
      file = File.open(path(".install.lock"), "a", 0o600)
      found = file.info
      owned = found.file? && found.owner_id.to_u32 == ToolchainInstaller.uid
      if !owned || ToolchainInstaller.link?(path(".install.lock"))
        file.close
        raise Error.new("expected an owned regular file (no symlink): #{path(".install.lock")}")
      end
      begin
        file.flock_exclusive(blocking: false)
      rescue IO::Error
        file.close
        raise Error.new("another Caramel toolchain installer is already running")
      end
      file
    end

    private def check_receipt(receipt : String) : Nil
      ToolchainInstaller.require_owned_file(receipt)
      state = JSON.parse(File.read(receipt)).as_h?
      raise Error.new("installation receipt must be an object") unless state
      @state = state
      if @state["root"]?.try(&.as_s?) != @root
        raise Error.new("installation was moved; install into a fresh prefix")
      end
      format = @state["version"]?.try(&.as_i?)
      if format && format > RECEIPT_FORMAT
        raise Error.new("#{receipt} was written by a newer Caramel (receipt format #{format}); " \
                        "this installer reads format #{RECEIPT_FORMAT}. Run that release's " \
                        "scripts/install-toolchain")
      end
      if format != RECEIPT_FORMAT || ToolchainInstaller.digests(@state["selection"]?) != @selection
        raise Error.new("installation receipt differs from this toolchain release")
      end
      unless {"installing", "complete"}.includes?(@state["status"]?.try(&.as_s?))
        raise Error.new("unrecognized installation state")
      end
    end

    private def save : Nil
      ToolchainInstaller.atomic_write(ToolchainInstaller.canonical_json(@state), path(RECEIPT_NAME))
    end

    def prepare : Nil
      PREPARED_DIRECTORIES.each { |relative| ToolchainInstaller.directory(@root, relative) }
      @payloads.keys.sort!.each do |name|
        data = @payloads[name]
        file = path(name)
        parent = File.dirname(name)
        ToolchainInstaller.directory(@root, parent) unless parent == "."
        if ToolchainInstaller.info(file)
          ToolchainInstaller.require_owned_file(file)
          next if File.read(file) == data
          unless ToolchainInstaller.launcher?(name)
            raise Error.new("authored toolchain file differs; preserved: #{name}")
          end
        end
        executable = name.starts_with?("bin/") || ToolchainInstaller.launcher?(name)
        ToolchainInstaller.atomic_write(data, file, executable ? 0o700 : 0o600)
      end
    end

    private def artifact_hashes : Hash(String, String)
      CRITICAL.to_h do |name|
        file = path(name)
        parent = File.dirname(file)
        while parent != @root && parent != "/"
          if ToolchainInstaller.link?(parent)
            raise Error.new("artifact parent cannot be a symlink: #{parent}")
          end
          parent = File.dirname(parent)
        end
        ToolchainInstaller.require_owned_file(file)
        {name, ToolchainInstaller.file_sha256(file)}
      end
    end

    private def verify_aliases : Nil
      ALIASES.each do |name, target|
        alias_path = path(name)
        found = ToolchainInstaller.info(alias_path)
        next if found && found.symlink? && found.owner_id.to_u32 == ToolchainInstaller.uid &&
                File.readlink(alias_path) == target
        raise Error.new("toolchain alias verification failed: #{name}")
      end
    end

    def verified? : Bool
      return false unless @state["status"]?.try(&.as_s?) == "complete"
      recorded = ToolchainInstaller.digests(@state["artifacts"]?)
      unless recorded && recorded.keys.sort! == CRITICAL.sort
        raise Error.new("toolchain artifact inventory verification failed")
      end
      @payloads.each do |name, data|
        next if ToolchainInstaller.launcher?(name)
        file = path(name)
        ToolchainInstaller.require_owned_file(file)
        next if File.read(file) == data
        raise Error.new("toolchain configuration verification failed: #{name}")
      end
      if artifact_hashes != recorded
        raise Error.new("toolchain artifact verification failed; " \
                        "preserve this prefix for inspection")
      end
      verify_aliases
      true
    end

    def complete : Nil
      verify_aliases
      @state["artifacts"] = JSON.parse(artifact_hashes.to_json)
      @state["selection"] = JSON.parse(@selection.to_json)
      @state["status"] = JSON::Any.new("complete")
      save
    end

    # After a verified reuse: this release's launchers replace another
    # release's, and the receipt records the identity without launchers.
    def refresh_launchers : Nil
      changed = false
      @payloads.keys.sort!.each do |name|
        next unless ToolchainInstaller.launcher?(name)
        file = path(name)
        ToolchainInstaller.directory(@root, File.dirname(name))
        if ToolchainInstaller.info(file)
          ToolchainInstaller.require_owned_file(file)
          next if File.read(file) == @payloads[name]
        end
        ToolchainInstaller.atomic_write(@payloads[name], file, 0o700)
        changed = true
      end
      return unless changed || ToolchainInstaller.digests(@state["selection"]?) != @selection
      @state["selection"] = JSON.parse(@selection.to_json)
      save
    end

    def install_payloads(crystal_archive : String?, mise_binary : String?) : Nil
      mise = install_mise(mise_binary)
      env = ToolchainInstaller.provider_environment(@root, ENV)
      project = path("project")
      configuration = path("project/caramel-toolchain.toml")
      ToolchainInstaller.checked([mise, "trust", configuration], project, env, forward: true)
      ToolchainInstaller.checked([mise, "install", "--locked"], project, env, forward: true)
      install_crystal(crystal_archive || raise Error.new("installing needs --crystal-archive"))
      create_aliases
      install_coredns
      env["CARAMEL_TOOLCHAIN_ROOT"] = @root
      smoke = path("project/smoke")
      build = [path("bin/crystal"), "build", path("project/smoke.cr"), "-o", smoke]
      ToolchainInstaller.checked(build, project, env, forward: true)
      ToolchainInstaller.checked([smoke], @root, env, forward: true)
      verify_native_tools(env)
    end

    private def install_mise(local : String?) : String
      mise = path("bin/mise")
      unless ToolchainInstaller.info(mise)
        temp = ToolchainInstaller.temporary_directory(@root, ".mise-download-")
        begin
          downloaded = File.join(temp, "mise")
          local ? File.copy(local, downloaded) : ToolchainInstaller.download(MISE_URL, downloaded)
          if ToolchainInstaller.file_sha256(downloaded) != MISE_SHA
            raise Error.new("mise checksum verification failed")
          end
          ToolchainInstaller.atomic_write(File.read(downloaded).to_slice, mise, 0o700)
        ensure
          FileUtils.rm_rf(temp)
        end
      end
      ToolchainInstaller.require_owned_file(mise)
      if ToolchainInstaller.file_sha256(mise) != MISE_SHA
        raise Error.new("existing mise checksum verification failed; preserved")
      end
      mise
    end

    # Unpacks the official archive, checked against the digest this release
    # pins, into data/installs. A finished unpack is renamed into place, so
    # an existing directory is complete; the receipt's hashes verify it.
    private def install_crystal(archive : String) : Nil
      target = path(CRYSTAL)
      return if ToolchainInstaller.info(target)
      name = "crystal-#{CRYSTAL_RELEASE}-linux-#{ARCHITECTURE}.tar.gz"
      pinned = @payloads["project/crystal-linux.sha256"].each_line.compact_map do |line|
        digest, _, file = line.partition("  ")
        digest if file.strip == name
      end.first?
      raise Error.new("crystal-linux.sha256 pins no digest for #{name}") unless pinned
      if ToolchainInstaller.file_sha256(archive) != pinned
        raise Error.new("Crystal archive checksum failed; installation was not changed")
      end
      parent = File.dirname(target)
      ToolchainInstaller.directory(@root, File.dirname(CRYSTAL))
      stage = ToolchainInstaller.temporary_directory(parent, ".crystal-install-")
      begin
        ToolchainInstaller.checked(["tar", "-xzf", archive, "-C", stage, "--no-same-owner",
                                    "--strip-components=1"], @root, {"PATH" => "/usr/bin:/bin"})
        File.chmod(stage, 0o700)
        File.rename(stage, target)
      rescue ex
        FileUtils.rm_rf(stage)
        raise ex
      end
    end

    private def create_aliases : Nil
      ALIASES.each do |name, target|
        alias_path = path(name)
        if ToolchainInstaller.info(alias_path)
          next if ToolchainInstaller.link?(alias_path) && File.readlink(alias_path) == target
          raise Error.new("tool alias conflicts with existing file: #{name}")
        end
        File.symlink(target, alias_path)
      end
    end

    # CoreDNS, which mise does not carry: the archive and the binary in it
    # are both checked against the manifest's digests, as
    # install_latte_tools.swift checks them on macOS.
    private def install_coredns : Nil
      entry = JSON.parse(@payloads[LATTE_TOOLS])["coredns"]
      version = entry["version"].as_s
      parent = path("data/installs/github-coredns-coredns")
      target = File.join(parent, version)
      ToolchainInstaller.directory(@root, "data/installs/github-coredns-coredns")
      return if ToolchainInstaller.info(target)
      temp = ToolchainInstaller.temporary_directory(parent, ".coredns-install-")
      begin
        archive = File.join(temp, "coredns.tgz")
        ToolchainInstaller.download(entry["url"].as_s, archive)
        if ToolchainInstaller.file_sha256(archive) != entry["archive_sha256"].as_s
          raise Error.new("CoreDNS archive checksum failed; installation was not changed")
        end
        tar = {"PATH" => "/usr/bin:/bin"}
        listing = ToolchainInstaller.checked(["tar", "-tzf", archive], @root, tar)
        raise Error.new("unexpected CoreDNS archive contents") unless listing.stdout == "coredns\n"
        stage = File.join(temp, "payload")
        Dir.mkdir(stage, 0o700)
        unpack = ["tar", "-xzf", archive, "-C", stage, "--no-same-owner", "coredns"]
        ToolchainInstaller.checked(unpack, @root, tar)
        binary = File.join(stage, "coredns")
        found = ToolchainInstaller.info(binary)
        unless found && found.file? && found.size <= COREDNS_LIMIT
          raise Error.new("unexpected CoreDNS archive contents")
        end
        if ToolchainInstaller.file_sha256(binary) != entry["binary_sha256"].as_s
          raise Error.new("CoreDNS binary checksum failed; installation was not changed")
        end
        File.chmod(binary, 0o755)
        receipt = File.join(stage, "receipt.json")
        ToolchainInstaller.atomic_write(ToolchainInstaller.canonical_json(entry), receipt)
        File.rename(stage, target)
      ensure
        FileUtils.rm_rf(temp)
      end
    end

    private def probes : Array({Array(String), String})
      installs = path("data/installs")
      postgres = ->(version : String, tool : String) do
        {["#{installs}/conda-postgresql/#{version}/bin/#{tool}", "--version"],
         "#{tool} (PostgreSQL) #{version}"}
      end
      [
        {[path("#{CRYSTAL}/bin/crystal"), "--version"], "Crystal 1.22.3"},
        {[path("#{CRYSTAL}/bin/shards"), "--version"], "Shards 0.20.0"},
        {["#{installs}/aqua-caddyserver-caddy/2.11.9/caddy", "version"], "v2.11.9"},
        postgres.call("19.0", "postgres"),
        postgres.call("19.0", "initdb"),
        postgres.call("19.0", "pg_ctl"),
        postgres.call("19.0", "psql"),
        postgres.call("19.0", "pg_upgrade"),
        postgres.call("18.7", "postgres"),
        postgres.call("18.7", "pg_ctl"),
        {["#{installs}/conda-openssl/3.6.5/bin/openssl", "version"], "OpenSSL 3.6.5"},
        {["#{installs}/conda-pkgconf/3.0.7/bin/pkgconf", "--version"], "3.0.7"},
        {["#{installs}/github-coredns-coredns/1.15.0/coredns", "-version"], "CoreDNS-1.15.0"},
        {[path("project/smoke")], %({"message":"Caramel","regex":"0","decimal":"0.3"})},
      ]
    end

    # Runs each tool and records what it printed and, from ldd, every
    # library it loads, in project/native-verification.json.
    private def verify_native_tools(env : Hash(String, String)) : Nil
      evidence = probes.map do |command, expected|
        result = ToolchainInstaller.checked(command, @root, env)
        unless result.stdout.starts_with?(expected)
          raise Error.new("native tool version/output differs: #{command[0]}")
        end
        ldd = ToolchainInstaller.capture(["ldd", command[0]], @root, env)
        libraries = ToolchainInstaller.linked_libraries(ldd.stdout + ldd.stderr, @root, command[0])
        {"command" => command, "output" => result.stdout.strip, "libraries" => libraries}
      end
      ToolchainInstaller.atomic_write(ToolchainInstaller.canonical_json(evidence),
        path("project/native-verification.json"))
    end
  end

  def self.preflight : Nil
    {% unless flag?(:linux) %}
      raise Error.new("this installer is for Linux; on macOS run scripts/install-toolchain")
    {% end %}
    raise Error.new("run scripts/install-toolchain as yourself, not as root") if uid == 0
    %w[cc curl tar sha256sum ldd].each do |tool|
      next if Process.find_executable(tool)
      raise Error.new("#{tool} is required; install it with your system's package manager")
    end
  end

  def self.pointer_path : String
    File.join(repository_root, ".caramel-toolchain")
  end

  def self.record(installation : Installation) : Nil
    pointer = pointer_path
    atomic_write("#{installation.root}\n", pointer, 0o644)
    puts "Recorded in #{pointer}; Caramel commands in this checkout use this toolchain."
  end

  # Without --root: the toolchain the checkout already records, when its
  # receipt is for this release (so a rerun verifies or resumes it),
  # otherwise a new directory named for this release in Caramel's
  # toolchains directory.
  def self.default_root : String
    selection = Installation.identity(Installation.release_payloads(repository_root))
    if (recorded = read_pointer(pointer_path)) && (receipt = recorded_selection(recorded))
      return recorded if receipt == selection
    end
    File.join(caramel_home, "toolchains", data_sha256(canonical_json(selection))[0, 12])
  end

  private def self.recorded_selection(root : String) : Hash(String, String)?
    receipt = JSON.parse(File.read(File.join(root, RECEIPT_NAME))).as_h?
    digests(receipt.try(&.["selection"]?))
  rescue File::Error | JSON::ParseException
    nil
  end

  def self.install(root : String?,
                   offline : Bool,
                   crystal_archive : String?,
                   mise_binary : String?) : Nil
    preflight
    selected = root || default_root
    expanded = Path[selected].expand(home: true).to_s
    if offline && !info(File.join(expanded, RECEIPT_NAME))
      raise Error.new("offline use requires a completed verified installation")
    end
    installation = Installation.new(selected, repository_root)
    installation.claim
    if installation.verified?
      installation.refresh_launchers
      puts "Verified installed Caramel toolchain: #{installation.root}"
      return record(installation)
    end
    raise Error.new("offline use requires a completed verified installation") if offline
    installation.prepare
    installation.install_payloads(crystal_archive, mise_binary)
    installation.prepare
    installation.complete
    puts "Installed and verified Caramel toolchain: #{installation.root}"
    record(installation)
  end

  USAGE = <<-TEXT
    usage: install-toolchain [-h] [--root ROOT] [--offline] [--mise-binary MISE_BINARY]

    Install Caramel's pinned Linux tools into one private, durable prefix and record it
    in this checkout's .caramel-toolchain.

    This component installs no system services, DNS, certificates, or databases.
    It needs a C compiler (cc), curl, tar, sha256sum and ldd.

    options:
      -h, --help                 show this help message and exit
      --root ROOT                installation directory (default: the toolchain this checkout
                                 records, if it is this release; otherwise a directory named for
                                 this release in Caramel's toolchains directory)
      --offline                  verify and reuse a completed installation without downloads
      --mise-binary MISE_BINARY  reuse a local mise binary after verifying the pinned SHA-256
    TEXT

  def self.usage_error(message : String) : NoReturn
    STDERR.puts USAGE.lines.first
    STDERR.puts "install-toolchain: error: #{message}"
    exit 2
  end

  def self.main(args : Array(String)) : Nil
    root = nil
    mise_binary = nil
    crystal_archive = nil
    offline = false
    index = 0
    while index < args.size
      arg = args[index]
      case arg
      when "-h", "--help"
        puts USAGE
        exit 0
      when "--offline"
        offline = true
      when "--root", "--mise-binary", "--crystal-archive"
        index += 1
        usage_error("argument #{arg}: expected one argument") if index >= args.size
        case arg
        when "--root"        then root = args[index]
        when "--mise-binary" then mise_binary = args[index]
        else                      crystal_archive = args[index]
        end
      else
        usage_error("unrecognized arguments: #{arg}")
      end
      index += 1
    end
    install(root, offline, crystal_archive, mise_binary)
  rescue ex : Error | File::Error | IO::Error | JSON::ParseException
    STDERR.puts "install-toolchain: #{ex.message}"
    exit 1
  end
end

Process.on_terminate do
  STDERR.puts "Installation interrupted. Rerun the same command to resume."
  exit 130
end
Caramel::ToolchainInstaller.main(ARGV)
