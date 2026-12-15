require "c/fcntl"
require "c/sys/stat"
require "c/unistd"

lib LibC
  IN_MODIFY      = 0x00000002_u32
  IN_ATTRIB      = 0x00000004_u32
  IN_MOVED_FROM  = 0x00000040_u32
  IN_MOVED_TO    = 0x00000080_u32
  IN_CREATE      = 0x00000100_u32
  IN_DELETE      = 0x00000200_u32
  IN_DELETE_SELF = 0x00000400_u32
  IN_MOVE_SELF   = 0x00000800_u32
  IN_UNMOUNT     = 0x00002000_u32
  IN_Q_OVERFLOW  = 0x00004000_u32
  IN_IGNORED     = 0x00008000_u32
  IN_ONLYDIR     = 0x01000000_u32
  IN_DONT_FOLLOW = 0x02000000_u32
  IN_EXCL_UNLINK = 0x04000000_u32
  IN_ISDIR       = 0x40000000_u32

  fun inotify_init1(flags : Int) : Int
  fun inotify_add_watch(fd : Int, pathname : Char*, mask : UInt32) : Int
  fun inotify_rm_watch(fd : Int, wd : Int) : Int
end

module Caramel::Latte
  # Recursive Linux inotify watcher, with the contract of the macOS kqueue
  # watcher. One inotify descriptor holds a watch on every watched directory
  # and on each watched file named directly. A directory's watch reports its
  # entries' changes by name, so files inside it need no watch of their own.
  # A new directory gains a watch, and a vanished one releases its watches.
  # Missing watched paths are picked up through their parent directories
  # ("anchors"). Entries whose names start with a dot are ignored, as the
  # kqueue watcher never watches them.
  #
  # The descriptor is non-blocking: `#changed?` drains it and sleeps between
  # checks, as the kqueue watcher does, so the calling fiber never blocks the
  # scheduler and the tree is never polled.
  class Watcher
    ENTRIES   = LibC::IN_CREATE | LibC::IN_DELETE | LibC::IN_MOVED_FROM | LibC::IN_MOVED_TO
    CONTENTS  = LibC::IN_MODIFY | LibC::IN_ATTRIB
    GONE      = LibC::IN_DELETE_SELF | LibC::IN_MOVE_SELF | LibC::IN_UNMOUNT
    NO_FOLLOW = LibC::IN_DONT_FOLLOW | LibC::IN_EXCL_UNLINK
    INTERVAL  = 25.milliseconds
    # The kernel's event header: wd, mask, cookie and the name's length.
    HEADER = 16

    class Error < Exception
    end

    private enum Kind
      Anchor    # a directory above a watched path; only its entries matter
      Directory # recursive
      File
    end

    private record Watch,
      wd : Int32,
      path : String,
      kind : Kind,
      device : UInt64,
      inode : UInt64

    @watches = {} of Int32 => Watch
    @paths = {} of String => Int32
    @buffer = Bytes.new(64 * 1024)
    @anchors = [] of String
    @targets : Array(String)
    @fd : Int32

    # Watches each of *relative_paths* under *root*: directories recursively,
    # files directly. Paths may be missing; they are watched once created.
    def initialize(root : String, relative_paths : Array(String))
      @root = Path[root].expand.normalize.to_s
      @targets = relative_paths.map { |relative| Path[@root, relative].normalize.to_s }.uniq!
      @targets.each do |target|
        parent = File.dirname(target)
        while parent.starts_with?(@root) && !@targets.includes?(parent)
          @anchors << parent unless @anchors.includes?(parent)
          break if parent == @root
          parent = File.dirname(parent)
        end
      end
      # Outer anchors first: replacing one drops every watch beneath it.
      @anchors.sort_by!(&.size)
      @fd = LibC.inotify_init1(LibC::O_NONBLOCK | LibC::O_CLOEXEC)
      raise Error.new("inotify: #{Errno.value.message}") if @fd == -1
      reconcile
    end

    # Returns true as soon as a watched path changes, or false once *timeout*
    # passes without a change.
    def changed?(timeout : Time::Span) : Bool
      raise Error.new("Watcher is closed") if closed?
      deadline = Time.instant + timeout
      loop do
        return true if drain
        remaining = deadline - Time.instant
        return false unless remaining.positive?
        sleep(remaining < INTERVAL ? remaining : INTERVAL)
      end
    end

    # Closing the descriptor releases every watch it holds.
    def close : Nil
      return if closed?
      @watches.clear
      @paths.clear
      LibC.close(@fd)
      @fd = -1
    end

    def closed? : Bool
      @fd == -1
    end

    def finalize
      close
    end

    private def drain : Bool
      changed = false
      loop do
        count = LibC.read(@fd, @buffer.to_unsafe, @buffer.size)
        if count == -1
          return changed if Errno.value.in?(Errno::EAGAIN, Errno::EWOULDBLOCK)
          next if Errno.value == Errno::EINTR
          raise Error.new("inotify: #{Errno.value.message}")
        end
        offset = 0
        while offset + HEADER <= count
          wd, mask, length = header(offset)
          name = name(offset, length)
          offset += HEADER + length
          changed = true if handle(wd, mask, name)
        end
      end
    end

    private def header(offset : Int32) : {Int32, UInt32, Int32}
      format = IO::ByteFormat::SystemEndian
      wd = format.decode(Int32, @buffer[offset, 4])
      mask = format.decode(UInt32, @buffer[offset + 4, 4])
      length = format.decode(UInt32, @buffer[offset + 12, 4]).to_i32
      {wd, mask, length}
    end

    # The entry's name, without the kernel's padding, or nil for the watch itself.
    private def name(offset : Int32, length : Int32) : String?
      return if length.zero?
      raw = @buffer[offset + HEADER, length]
      size = raw.index(0_u8) || length
      String.new(raw[0, size])
    end

    # Applies one event and returns whether it changed a watched path.
    private def handle(wd : Int32, mask : UInt32, name : String?) : Bool
      if mask & LibC::IN_Q_OVERFLOW != 0
        restart
        return true
      end
      # A watch removed earlier, by us or by the kernel (IN_IGNORED).
      return false unless watch = @watches[wd]?
      # IN_IGNORED: the kernel dropped the watch; removing it again is harmless.
      if mask & (GONE | LibC::IN_IGNORED) != 0
        remove(watch)
        return true
      end
      return true if watch.kind.file?
      return false unless name
      entry(watch, name, mask)
    end

    # An event on an entry of a watched directory or an anchor.
    private def entry(watch : Watch, name : String, mask : UInt32) : Bool
      path = "#{watch.path}/#{name}"
      if watch.kind.anchor?
        return false unless relevant?(path)
        reconcile
        return true
      end
      return false if name.starts_with?('.')
      if mask & LibC::IN_ISDIR != 0 && mask & ENTRIES != 0
        if mask & (LibC::IN_DELETE | LibC::IN_MOVED_FROM) != 0
          @paths[path]?.try { |descriptor| @watches[descriptor]?.try { |child| remove(child) } }
        else
          watch(path, anchor: false)
        end
      end
      true
    end

    # Whether *path*, an entry of an anchor, is a watched path or leads to one.
    private def relevant?(path : String) : Bool
      @targets.includes?(path) || @anchors.includes?(path)
    end

    private def reconcile : Nil
      @anchors.each { |path| watch(path, anchor: true) }
      @targets.each { |path| watch(path, anchor: false) }
    end

    # After a queue overflow nothing is known: drop every watch and start over.
    private def restart : Nil
      @watches.each_value { |watch| LibC.inotify_rm_watch(@fd, watch.wd) }
      @watches.clear
      @paths.clear
      reconcile
    end

    # Watches subdirectories of *directory*; its files report through it.
    private def rescan(directory : String) : Nil
      names = begin
        Dir.children(directory).reject(&.starts_with?('.'))
      rescue File::Error
        [] of String
      end
      names.each do |name|
        path = "#{directory}/#{name}"
        watch(path, anchor: false) if File.info?(path, follow_symlinks: false).try(&.directory?)
      end
    end

    # Adds the watch before listing a directory's entries, so an entry created
    # meanwhile is either listed or reported by the new watch.
    # ameba:disable Metrics/CyclomaticComplexity -- one branch per inotify registration outcome
    private def watch(path : String, anchor : Bool) : Nil
      existing = @paths[path]?.try { |descriptor| @watches[descriptor]? }
      status = stat(path)
      unless status && watchable?(status, anchor)
        remove(existing) if existing
        return
      end
      return if existing && existing.device == status.st_dev && existing.inode == status.st_ino
      remove(existing) if existing
      kind = directory?(status) ? (anchor ? Kind::Anchor : Kind::Directory) : Kind::File
      wd = LibC.inotify_add_watch(@fd, path, mask(kind))
      if wd == -1
        if Errno.value.in?(Errno::ENOSPC, Errno::EMFILE)
          raise Error.new("Too many directories to watch under #{@root}: " \
                          "raise fs.inotify.max_user_watches (#{Errno.value.message})")
        end
        return # vanished or replaced by a symlink; the parent reports it
      end
      # The inode watched must be the one checked: a replacement is reported
      # by the parent, which watches the new one.
      after = stat(path)
      unless after && after.st_ino == status.st_ino && after.st_dev == status.st_dev
        LibC.inotify_rm_watch(@fd, wd)
        return
      end
      # inotify keeps one watch per inode; a second path to it (a hard link)
      # is reported through the first.
      return if @watches.has_key?(wd)
      @watches[wd] = Watch.new(wd, path, kind, status.st_dev.to_u64, status.st_ino.to_u64)
      @paths[path] = wd
      rescan(path) if kind.directory?
    end

    private def mask(kind : Kind) : UInt32
      case kind
      in .anchor?    then ENTRIES | GONE | NO_FOLLOW | LibC::IN_ONLYDIR
      in .directory? then ENTRIES | CONTENTS | GONE | NO_FOLLOW | LibC::IN_ONLYDIR
      in .file?      then CONTENTS | GONE | LibC::IN_DONT_FOLLOW
      end
    end

    private def stat(path : String) : LibC::Stat?
      status = uninitialized LibC::Stat
      LibC.lstat(path, pointerof(status)) == 0 ? status : nil
    end

    private def directory?(status : LibC::Stat) : Bool
      status.st_mode.to_i32 & LibC::S_IFMT == LibC::S_IFDIR
    end

    # Anchors are directories; symlinks and special files are never followed.
    private def watchable?(status : LibC::Stat, anchor : Bool) : Bool
      directory?(status) || (!anchor && status.st_mode.to_i32 & LibC::S_IFMT == LibC::S_IFREG)
    end

    # Removes *watch* and every watch beneath it.
    private def remove(watch : Watch) : Nil
      prefix = watch.path + "/"
      [watch.path].concat(@paths.keys.select(&.starts_with?(prefix))).each do |path|
        next unless wd = @paths.delete(path)
        LibC.inotify_rm_watch(@fd, wd) if @watches.delete(wd)
      end
    end
  end
end
