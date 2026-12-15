module Caramel::Latte
  # Commands and directories that differ between the systems Caramel is
  # developed on: macOS, and Linux for development boxes (#334). Each is an
  # absolute path so a PATH entry cannot stand in for it.
  module Host
    {% if flag?(:darwin) %}
      # Opens a URL in the user's browser.
      OPEN = "/usr/bin/open"
      # Lists the processes that hold a port.
      LSOF = "/usr/sbin/lsof"
      # The shared temporary directory by its resolved path: /tmp is a symlink.
      SHARED_TMP = "/private/tmp"
    {% else %}
      OPEN       = "/usr/bin/xdg-open"
      LSOF       = "/usr/bin/lsof"
      SHARED_TMP = "/tmp"
    {% end %}

    # Opens *url* in the user's browser. False when the opener fails or is
    # missing, as on a box with no desktop.
    def self.open(url : String) : Bool
      Process.run(OPEN, [url], output: Process::Redirect::Close,
        error: Process::Redirect::Close).success?
    rescue IO::Error | File::Error
      false
    end
  end
end
