require "../process"
require "../server"

module Caramel::Latte
  # The opt-in login item on Linux: a systemd user unit that starts Latte when
  # the user's systemd manager starts, at their first login. Without it, Frappé
  # starts Latte when a command needs it.
  class LoginItem
    LABEL     = "dev.caramel.latte"
    SYSTEMCTL = "/usr/bin/systemctl"

    getter label : String
    getter file : String

    def initialize(@arguments : Array(String), @label : String = LABEL,
                   directory : String = LoginItem.units_directory)
      @file = File.join(directory, "#{@label}.service")
    end

    # Runs `latte daemon --detach` from the checkout of *latte*.
    def self.for_latte(latte : String) : LoginItem
      new([latte, "daemon", "--detach"])
    end

    # Where systemd looks for the user's own units.
    def self.units_directory : String
      config = ENV["XDG_CONFIG_HOME"]?.presence
      config = File.join(Path.home.to_s, ".config") unless config && Path[config].absolute?
      File.join(config, "systemd/user")
    end

    # WantedBy=default.target starts Latte with the user's manager, and
    # enabling with --now starts it on install. There is no Restart:
    # `latte stop` means stopped, and Frappé restarts Latte on demand after a
    # crash. KillMode=process stops only the daemon, as Latte's services
    # survive `latte stop`; this is launchd's AbandonProcessGroup.
    def render : String
      <<-UNIT
        [Unit]
        Description=Caramel Latte, the local development environment

        [Service]
        Type=exec
        ExecStart=#{@arguments.map { |argument| LoginItem.quote(argument) }.join(' ')}
        KillMode=process

        [Install]
        WantedBy=default.target

        UNIT
    end

    # *argument* as one word of an ExecStart line: double-quoted with C
    # escapes, and with systemd's specifiers (%) and variables ($) doubled.
    def self.quote(argument : String) : String
      quoted = String.build do |io|
        argument.each_char do |char|
          case char
          when '\\', '"' then io << '\\' << char
          when '\n'      then io << "\\n"
          when '%'       then io << "%%"
          when '$'       then io << "$$"
          else                io << char
          end
        end
      end
      %("#{quoted}")
    end

    # Writes the unit, then enables and starts it, replacing an earlier copy
    # of the same item.
    def install : Nil
      directory = File.dirname(@file)
      Dir.mkdir_p(directory, 0o755)
      if info = File.info?(@file, follow_symlinks: false)
        unless info.file? && info.owner_id.to_i64? == LibC.getuid.to_i64
          message = "#{@file} is not a file you own; remove it and try again"
          raise PublicError.new("login_item", message)
        end
      end
      disable
      temporary = File.join(directory, ".#{@label}.#{Random::Secure.hex(6)}.tmp")
      begin
        File.write(temporary, render, perm: 0o644)
        File.rename(temporary, @file)
      ensure
        File.delete?(temporary)
      end
      systemctl("daemon-reload")
      systemctl("enable", "--now", unit)
    end

    # Disables and stops the unit, which ends the daemon it started, and
    # deletes it. Returns false when it was neither running nor installed.
    def uninstall : Bool
      loaded = disable
      present = File.info?(@file, follow_symlinks: false)
      if present
        File.delete(@file)
        run("daemon-reload")
      end
      loaded || !present.nil?
    end

    private def unit : String
      "#{@label}.service"
    end

    private def disable : Bool
      active = run("is-active", "--quiet", unit).success?
      run("disable", "--now", unit)
      active
    end

    private def systemctl(*arguments : String) : Nil
      result = run(*arguments)
      return if result.success?
      message = "systemctl --user #{arguments.join(' ')} failed: #{result.stderr.strip}"
      message += " (Latte's login item needs a systemd user session)" if no_manager?(result)
      raise PublicError.new("login_item", message)
    end

    private def run(*arguments : String) : ProcessResult
      ProcessRunner.run([SYSTEMCTL, "--user"] + arguments.to_a, timeout: 30.seconds)
    end

    private def no_manager?(result : ProcessResult) : Bool
      result.stderr.includes?("Failed to connect to bus") ||
        result.stderr.includes?("No medium found")
    end
  end
end
