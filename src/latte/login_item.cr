# The opt-in login item starts Latte when the user logs in: a LaunchAgent on
# macOS, a systemd user unit on Linux. Both define `Caramel::Latte::LoginItem`
# with the same contract.
{% if flag?(:linux) %}
  require "./login_item/systemd"
{% else %}
  require "./login_item/launch_agent"
{% end %}
