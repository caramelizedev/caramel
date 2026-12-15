require "spec"
require "json"
require "file_utils"
require "../../src/latte/login_item"

{% if flag?(:linux) %}
  describe Caramel::Latte::LoginItem do
    it "renders a systemd user unit that starts the checkout's Latte at login " \
       "and leaves its services alone" do
      latte = "/home/bob/R&D \"caramel\" 100%/$HOME/bin/latte"
      unit = Caramel::Latte::LoginItem.for_latte(latte).render
      lines = unit.lines
      lines.should contain(%(ExecStart="/home/bob/R&D \\"caramel\\" 100%%/$$HOME/bin/latte" ) +
                           %("daemon" "--detach"))
      lines.should contain("Type=exec")
      lines.should contain("KillMode=process")
      lines.should contain("WantedBy=default.target")
      lines.any?(&.starts_with?("Restart")).should be_false
    end

    it "keeps the unit in the user's systemd configuration directory" do
      previous = ENV["XDG_CONFIG_HOME"]?
      begin
        ENV["XDG_CONFIG_HOME"] = "/home/bob/config"
        Caramel::Latte::LoginItem.new([] of String).file
          .should eq("/home/bob/config/systemd/user/dev.caramel.latte.service")
        ENV["XDG_CONFIG_HOME"] = "relative"
        Caramel::Latte::LoginItem.new([] of String).file
          .should eq(File.join(Path.home.to_s, ".config/systemd/user/dev.caramel.latte.service"))
      ensure
        ENV["XDG_CONFIG_HOME"] = previous
      end
    end

    it "passes systemd's own unit check" do
      analyze = "/usr/bin/systemd-analyze"
      next pending!("systemd-analyze is not installed") unless File::Info.executable?(analyze)
      directory = File.tempname("caramel-login-item-", dir: Dir.tempdir)
      Dir.mkdir(directory, 0o700)
      begin
        item = Caramel::Latte::LoginItem.new(["/bin/true", "daemon"], directory: directory)
        File.write(item.file, item.render)
        error = IO::Memory.new
        # --user needs a runtime directory; the check reads only the unit.
        status = Process.run(analyze, ["verify", "--user", item.file],
          env: {"XDG_RUNTIME_DIR" => directory}, error: error)
        status.success?.should be_true, failure_message: error.to_s
      ensure
        FileUtils.rm_rf(directory)
      end
    end
  end
{% else %}
  # The plist at *path*, as macOS's plutil converts it to JSON.
  private def plist_json(path : String) : JSON::Any
    arguments = ["-convert", "json", "-o", "-", path]
    output = Process.run("/usr/bin/plutil", arguments, output: :pipe) do |process|
      process.output.gets_to_end
    end
    JSON.parse(output)
  end

  describe Caramel::Latte::LoginItem do
    it "renders a LaunchAgent that starts the checkout's Latte at login " \
       "and leaves its services alone" do
      directory = File.tempname("caramel-login-item-", dir: "/private/tmp")
      Dir.mkdir(directory, 0o700)
      begin
        latte = "/Users/bob/R&D <caramel>/bin/latte"
        item = Caramel::Latte::LoginItem.for_latte(latte)
        plist = File.join(directory, "agent.plist")
        File.write(plist, item.render)
        agent = plist_json(plist)
        agent["Label"].as_s.should eq("dev.caramel.latte")
        agent["ProgramArguments"].as_a.map(&.as_s).should eq([latte, "daemon", "--detach"])
        agent["RunAtLoad"].as_bool.should be_true
        agent["AbandonProcessGroup"].as_bool.should be_true
        agent.as_h.has_key?("KeepAlive").should be_false
        agents = File.join(Path.home.to_s, "Library/LaunchAgents")
        item.file.should eq(File.join(agents, "dev.caramel.latte.plist"))
      ensure
        FileUtils.rm_rf(directory)
      end
    end
  end
{% end %}
