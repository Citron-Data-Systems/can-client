# This file is responsible for configuring your application and its
# dependencies.
#
# This configuration file is loaded before any dependency and is restricted to
# this project.
import Config

# Enable the Nerves integration with Mix
Application.start(:nerves_bootstrap)

# Customize non-Elixir parts of the firmware. See
# https://hexdocs.pm/nerves/advanced-configuration.html for details.

config :nerves, :firmware, rootfs_overlay: "rootfs_overlay"

# Set the SOURCE_DATE_EPOCH date for reproducible builds.
# See https://reproducible-builds.org/docs/source-date-epoch/ for more information

config :nerves, source_date_epoch: "1740804004"

config :nerves, :firmware,
  fwup_conf:
    (case Mix.target() do
       :citron_cm5 -> "config/fwup-cm5.conf"
       :citron_rpi5 -> "config/fwup-pi5.conf"
       _ -> "config/fwup.conf"
     end)

if Mix.target() == :host do
  import_config "host.exs"
else
  import_config "target.exs"
end

# CM5 board debugging: hang instead of rebooting when the VM exits, so the
# error stays on the screen. A reboot drops the board's GPIO 2 power latch.
if Mix.target() == :citron_cm5 do
  config :nerves, :erlinit, hang_on_exit: true
end
