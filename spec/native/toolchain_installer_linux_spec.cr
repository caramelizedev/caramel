{% if flag?(:linux) %}
  require "spec"
  require "file_utils"
  require "../../tools/installer/toolchain_linux"

  private alias Installer = Caramel::ToolchainInstaller

  private def with_toolchain_root(&)
    base = File.tempname("caramel-installer-")
    Dir.mkdir(base, 0o700)
    root = File.join(base, "Toolchain With Spaces")
    Dir.mkdir(root, 0o700)
    begin
      yield File.realpath(root)
    ensure
      FileUtils.rm_rf(base)
    end
  end

  describe "Caramel's Linux toolchain installer" do
    it "records each library a dynamic tool loads from the toolchain or the system" do
      with_toolchain_root do |root|
        library = File.join(root, "data/installs/conda-gmp/6.3.0/lib/libgmp.so.10")
        Dir.mkdir_p(File.dirname(library))
        File.write(library, "")
        ldd = <<-LDD
          \tlinux-vdso.so.1 (0x00007ffd5b9f2000)
          \tlibgmp.so.10 => #{library} (0x00007f2a1c000000)
          \tlibc.so.6 => /lib/x86_64-linux-gnu/libc.so.6 (0x00007f2a1be00000)
          \t/lib64/ld-linux-x86-64.so.2 (0x00007f2a1c2a0000)
          LDD
        libraries = Installer.linked_libraries(ldd, root, "smoke")
        libraries.should contain(library)
        libraries.size.should eq(3)
      end
    end

    it "records no libraries for a static tool" do
      with_toolchain_root do |root|
        Installer.linked_libraries("\tnot a dynamic executable\n", root, "caddy").should be_empty
        Installer.linked_libraries("\tstatically linked\n", root, "crystal").should be_empty
      end
    end

    it "refuses a tool that loads a library from outside the toolchain and the system" do
      with_toolchain_root do |root|
        ldd = "\tlibssl.so.3 => /opt/homebrew/lib/libssl.so.3 (0x00007f2a1c000000)\n"
        expect_raises(Installer::Error, /outside Caramel or the system/) do
          Installer.linked_libraries(ldd, root, "openssl")
        end
      end
    end

    it "refuses a tool whose library is missing" do
      with_toolchain_root do |root|
        ldd = "\tlibpcre2-8.so.0 => not found\n"
        expect_raises(Installer::Error, /missing/) do
          Installer.linked_libraries(ldd, root, "smoke")
        end
      end
    end

    it "writes receipts with sorted keys and a final newline" do
      receipt = {"status" => "complete", "root" => "/t", "artifacts" => {"b" => "2", "a" => "1"}}
      json = Installer.canonical_json(receipt)
      json.should eq(<<-JSON)
        {
          "artifacts": {
            "a": "1",
            "b": "2"
          },
          "root": "/t",
          "status": "complete"
        }

        JSON
    end

    it "leaves the launchers out of a toolchain's identity" do
      recorded = JSON.parse(%({"launchers/crystal": "1", "project/mise.lock": "2"}))
      Installer.digests(recorded).should eq({"project/mise.lock" => "2"})
      Installer.digests(nil).should be_nil
    end

    it "computes the SHA-256 of data and of a file" do
      empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
      Installer.data_sha256("").should eq(empty)
      with_toolchain_root do |root|
        file = File.join(root, "empty")
        File.write(file, "")
        Installer.file_sha256(file).should eq(empty)
      end
    end

    it "gives mise private directories and empty configuration inside the toolchain" do
      with_toolchain_root do |root|
        inherited = {"HOME" => "/home/developer", "GITHUB_TOKEN" => "secret"}
        env = Installer.provider_environment(root, inherited)
        env["MISE_LOCKFILE_PLATFORMS"].should eq(Installer::LOCK_PLATFORM)
        env["MISE_DATA_DIR"].should eq(File.join(root, "data"))
        env["HOME"].should eq("/home/developer")
        env.has_key?("GITHUB_TOKEN").should be_false
        File.info(File.join(root, "data")).permissions.value.should eq(0o700)
        File.read(File.join(root, "config/empty.toml")).should eq("")
      end
    end

    it "resolves an installation root whose last components do not exist yet" do
      with_toolchain_root do |root|
        supplied = File.join(root, "a/../toolchains/new")
        Installer.canonical_root(supplied).should eq(File.join(root, "toolchains/new"))
      end
    end
  end
{% end %}
