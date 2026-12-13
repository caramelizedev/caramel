require "file_utils"
require "./process"

module Caramel::Latte
  # Explicit, versioned paths for Latte's native tools. No tool lookup goes
  # through PATH: this prevents an unrelated Herd/Homebrew installation from
  # becoming the owner of a managed service.
  class Toolchain
    POSTGRES_VERSION = "19.0"
    POSTGRES_MAJOR   = 19
    # The previous major's server stays in the toolchain so that Latte can
    # pg_upgrade a cluster an earlier release left (ADR 0016).
    PREVIOUS_POSTGRES_VERSION = "18.7"
    PREVIOUS_POSTGRES_MAJOR   = 18
    CADDY_VERSION             = "2.11.9"
    COREDNS_VERSION           = "1.15.0"
    OPENSSL_VERSION           = "3.6.5"

    class Unavailable < Exception
    end

    class VersionMismatch < Exception
      getter expected : Int32
      getter actual : Int32?
      getter expected_version : String?
      getter actual_version : String?

      def initialize(@expected : Int32,
                     @actual : Int32?,
                     @expected_version : String? = nil,
                     @actual_version : String? = nil)
        detail = if @actual_version
                   "found PostgreSQL #{@actual_version}"
                 elsif @actual
                   "found major #{@actual}"
                 else
                   "version could not be determined"
                 end
        required = @expected_version || "major #{@expected}"
        super("managed PostgreSQL #{required} is required; #{detail}")
      end
    end

    # A checkout's pointer to its toolchain root, written by
    # scripts/install-toolchain.
    POINTER = ".caramel-toolchain"

    getter root : String

    # The Caramel checkout that contains the running `bin/frappe` or
    # `bin/latte`.
    def self.executable_checkout : String?
      Process.executable_path.try { |path| File.expand_path("..", File.dirname(path)) }
    end

    # Where a checkout's toolchain lives, and why: CARAMEL_TOOLCHAIN_ROOT when
    # set (checks and deliberate overrides), otherwise the checkout's
    # .caramel-toolchain. Nil when neither exists.
    def self.locate(checkout : String?,
                    env : ENV.class | Hash(String, String) = ENV) : {String, String}?
      if (value = env["CARAMEL_TOOLCHAIN_ROOT"]?) && !value.empty?
        return {value, "CARAMEL_TOOLCHAIN_ROOT"}
      end
      return unless checkout
      pointer = File.join(checkout, POINTER)
      info = File.info?(pointer, follow_symlinks: false)
      return unless info
      # Whoever can rewrite the pointer chooses the compiler this user runs.
      owned = info.file? && info.owner_id.to_i64? == LibC.getuid.to_i64
      unless owned && (info.permissions.value & 0o022) == 0
        message = "#{pointer} must be a regular file you own that no one else can write"
        raise Unavailable.new(message)
      end
      root = File.read(pointer).lines.first?.try(&.strip) || ""
      unless Path[root].absolute?
        raise Unavailable.new("#{pointer} must name an absolute toolchain directory")
      end
      {root, POINTER}
    end

    # A checkout's toolchain (see `.locate`).
    def self.for_checkout(checkout : String? = executable_checkout,
                          env : ENV.class | Hash(String, String) = ENV) : Toolchain
      located = locate(checkout, env)
      unless located
        where = checkout ? " for #{checkout}" : ""
        message = "No Caramel toolchain is installed#{where}. " \
                  "Run scripts/install-toolchain."
        raise Unavailable.new(message)
      end
      new(located[0])
    end

    def initialize(root : String)
      @root = ""
      begin
        info = File.info(root, follow_symlinks: false)
        raise Unavailable.new("toolchain root must not be a symlink") if info.symlink?
        raise Unavailable.new("toolchain root must be a directory") unless info.directory?
        unless info.owner_id.to_i64? == LibC.getuid.to_i64
          raise Unavailable.new("toolchain root has foreign ownership")
        end
        if (info.permissions.value & 0o077) != 0
          raise Unavailable.new("toolchain root must be private")
        end
        @root = File.realpath(root)
      rescue File::Error
        raise Unavailable.new("managed toolchain root is unavailable: #{root}")
      end
    end

    def postgres : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/postgres")
    end

    def initdb : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/initdb")
    end

    def pg_ctl : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/pg_ctl")
    end

    def psql : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/psql")
    end

    def pg_dump : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/pg_dump")
    end

    def pg_restore : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/pg_restore")
    end

    def pg_config : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/pg_config")
    end

    def pg_upgrade : String
      executable("data/installs/conda-postgresql/#{POSTGRES_VERSION}/bin/pg_upgrade")
    end

    # The directory of this major's server programs, as pg_upgrade's
    # --new-bindir takes it.
    def postgres_bindir : String
      File.dirname(postgres)
    end

    # The directory of the previous major's server programs, for pg_upgrade's
    # --old-bindir. Each program pg_upgrade runs from it is checked as any
    # managed executable is.
    def previous_postgres_bindir : String
      %w[postgres pg_ctl pg_controldata].each do |name|
        executable("data/installs/conda-postgresql/#{PREVIOUS_POSTGRES_VERSION}/bin/#{name}")
      end
      File.dirname(previous_pg_ctl)
    end

    def previous_pg_ctl : String
      executable("data/installs/conda-postgresql/#{PREVIOUS_POSTGRES_VERSION}/bin/pg_ctl")
    end

    def previous_pg_controldata : String
      executable("data/installs/conda-postgresql/#{PREVIOUS_POSTGRES_VERSION}/bin/pg_controldata")
    end

    def openssl : String
      executable("data/installs/conda-openssl/#{OPENSSL_VERSION}/bin/openssl")
    end

    def caddy : String
      executable("data/installs/aqua-caddyserver-caddy/#{CADDY_VERSION}/caddy")
    end

    def coredns : String
      executable("data/installs/github-coredns-coredns/#{COREDNS_VERSION}/coredns")
    end

    def command(tool : Symbol, args : Enumerable(String) = [] of String) : Array(String)
      [executable_for(tool), *args.to_a]
    end

    def run(
      tool : Symbol,
      args : Enumerable(String) = [] of String,
      *,
      input : String? = nil,
      env : Hash(String, String?)? = nil,
      timeout : Time::Span = 30.seconds,
      output_limit : Int32 = ProcessRunner::MAX_OUTPUT_BYTES,
    ) : ProcessResult
      ProcessRunner.run(
        command(tool, args),
        input: input,
        env: environment(env),
        timeout: timeout,
        output_limit: output_limit,
      )
    end

    def postgres_major : Int32
      major_of_version(postgres_version)
    rescue
      raise VersionMismatch.new(POSTGRES_MAJOR, nil, POSTGRES_VERSION, nil)
    end

    def postgres_version : String
      result = version_report
      actual = parse_version("#{result.stdout}\n#{result.stderr}") rescue nil
      return actual if result.success? && actual
      raise VersionMismatch.new(POSTGRES_MAJOR, nil, POSTGRES_VERSION, nil)
    end

    def verify_postgres_version!(expected : String = POSTGRES_VERSION) : String
      result = version_report
      actual = parse_version("#{result.stdout}\n#{result.stderr}") rescue nil
      return actual if result.success? && actual && actual == expected
      actual_major = actual.try { |value| major_of_version(value) }
      raise VersionMismatch.new(POSTGRES_MAJOR, actual_major, expected, actual)
    end

    # Checks the previous major's server that the pg_upgrade step runs.
    def verify_previous_postgres_version! : String
      result = ProcessRunner.run(
        [File.join(previous_postgres_bindir, "postgres"), "--version"],
        env: environment,
        timeout: 5.seconds,
        output_limit: 4 * 1024,
      )
      actual = parse_version("#{result.stdout}\n#{result.stderr}") rescue nil
      return actual if result.success? && actual && actual == PREVIOUS_POSTGRES_VERSION
      actual_major = actual.try { |value| major_of_version(value) }
      raise VersionMismatch.new(PREVIOUS_POSTGRES_MAJOR, actual_major,
        PREVIOUS_POSTGRES_VERSION, actual)
    end

    def verify_postgres_major!(expected : Int32 = POSTGRES_MAJOR) : Int32
      actual_version = verify_postgres_version!(POSTGRES_VERSION)
      actual = parse_major(actual_version)
      unless actual == expected
        raise VersionMismatch.new(expected, actual, "#{expected}.x", actual_version)
      end
      actual
    end

    def environment(extra : Hash(String, String?)? = nil) : Hash(String, String?)
      values = {} of String => String?
      # The child gets only the isolated provider's helper directory and the
      # platform base utilities. The selected executable is still absolute.
      values["PATH"] = "#{File.join(@root, "bin")}:/usr/bin:/bin"
      values["CARAMEL_TOOLCHAIN_ROOT"] = @root
      values["LC_ALL"] = "C"
      %w[PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSERVICE PGOPTIONS PGPASSFILE].each do |key|
        values[key] = nil
      end
      if extra
        extra.each { |key, value| values[key] = value }
      end
      values
    end

    # What `postgres --version` prints, within 5 seconds and 4 KiB.
    private def version_report : ProcessResult
      ProcessRunner.run(
        [postgres, "--version"],
        env: environment,
        timeout: 5.seconds,
        output_limit: 4 * 1024,
      )
    end

    private def executable_for(tool : Symbol) : String
      case tool
      when :postgres   then postgres
      when :initdb     then initdb
      when :pg_ctl     then pg_ctl
      when :psql       then psql
      when :pg_dump    then pg_dump
      when :pg_restore then pg_restore
      when :pg_config  then pg_config
      when :pg_upgrade then pg_upgrade
      when :openssl    then openssl
      when :caddy      then caddy
      when :coredns    then coredns
      else
        raise ArgumentError.new("unknown managed tool #{tool}")
      end
    end

    private def executable(relative : String) : String
      path = File.join(@root, relative)
      begin
        info = File.info(path, follow_symlinks: false)
        raise Unavailable.new("managed executable is a symlink") if info.symlink?
        raise Unavailable.new("managed executable is not a regular file") unless info.file?
        unless info.owner_id.to_i64? == LibC.getuid.to_i64
          raise Unavailable.new("managed executable has foreign ownership")
        end
        if (info.permissions.value & 0o022) != 0
          begin
            # The selected provider root is explicitly owned by this user.
            # Normalize only its executable mode so later launches satisfy the
            # same private-file check; no global PATH or unrelated files are
            # changed.
            File.chmod(path, info.permissions.value & ~0o022)
            info = File.info(path, follow_symlinks: false)
          rescue
            raise Unavailable.new("managed executable is writable by another user")
          end
        end
        if (info.permissions.value & 0o022) != 0
          raise Unavailable.new("managed executable is writable by another user")
        end
        if (info.permissions.value & 0o111) == 0
          raise Unavailable.new("managed executable is not executable")
        end
        # Some package providers publish 0775 binaries. They are still safe
        # under Latte's boundary when the provider root itself is owner-only;
        # no other user can traverse into that root to modify or execute the
        # binary. The private-root check is performed during initialization.
        root_info = File.info(@root, follow_symlinks: false)
        foreign = root_info.owner_id.to_i64? != LibC.getuid.to_i64
        shared = (root_info.permissions.value & 0o077) != 0
        raise Unavailable.new("toolchain root must remain private") if foreign || shared
      rescue File::Error
        raise Unavailable.new("managed executable is unavailable: #{relative}")
      end
      path
    end

    private def parse_major(output : String) : Int32
      major_of_version(parse_version(output))
    end

    private def major_of_version(version : String) : Int32
      version.split('.').first.to_i
    end

    private def parse_version(output : String) : String
      match = output.match(/PostgreSQL\)?\s+(\d+(?:\.\d+)+)/)
      raise ArgumentError.new("unrecognized PostgreSQL version") unless match
      match[1]
    end
  end
end
