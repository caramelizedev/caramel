# `frappe dev` waits for source changes on kernel events (ADR 0012): kqueue on
# macOS, inotify on Linux. Both define `Caramel::Latte::Watcher` with the same
# contract.
{% if flag?(:linux) %}
  require "./watcher/inotify"
{% else %}
  require "./watcher/kqueue"
{% end %}
