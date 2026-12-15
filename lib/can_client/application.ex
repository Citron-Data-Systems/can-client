defmodule CanClient.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application
  alias NervesFlutterSupport.Udev

  defmodule CitronSupervisor do
    use Supervisor

    def start_link([]) do
      Supervisor.start_link(__MODULE__, [], name: __MODULE__)
    end

    @impl true
    def init([]) do
      children = [
        {DynamicSupervisor,
         name: CanClient.LuaRunner.Supervisor,
         strategy: :one_for_one,
         max_restarts: 100_000,
         max_seconds: 1},
        {CanClient.LuaRunner, []},
        {CanClient.CitronAPI, []},
        {CanClient.FrameHandler.VehicleMetaChannel, []},
        {CanClient.FrameHandler.WorldStateWriter.StateHolder, []},
        {CanClient.LogMessageForwarder, []}
      ]

      # effectively infinite restarts
      Supervisor.init(children, strategy: :one_for_one, max_restarts: 100_000, max_seconds: 1)
    end
  end

  @impl true
  def start(_type, _args) do
    grpc_server =
      {GRPC.Server.Supervisor, endpoint: CanClient.RPC.Endpoint, port: 50051, start_server: true}

    children =
      [
        grpc_server,
        CitronSupervisor,
        {DynamicSupervisor,
         name: CanClient.DynamicSupervisor,
         strategy: :one_for_one,
         max_restarts: 1000,
         max_seconds: 1}
      ] ++ children(Nerves.Runtime.mix_target())

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: CanClient.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # List all child processes to be supervised
  defp children(:host) do
    [
      {CanClient.MockFrameHandler, []}
    ]
  end

  defp children(target) do
    dri_card = get_output_card()

    launch_env = %{
      "FLUTTER_DRM_DEVICE" => "/dev/dri/#{dri_card}"
      # "GALLIUM_HUD" => "cpu+fps",
      # "GALLIUM_HUD_PERIOD" => "0.25",
      # "GALLIUM_HUD_SCALE" => "3",
      # "GALLIUM_HUD_VISIBLE" => "false",
      # "GALLIUM_HUD_TOGGLE_SIGNAL" => "10",
      # "FLUTTER_LOG_LEVELS" => "TRACE"
    }

    # [
    #   # Create a child that runs the Flutter embedder.
    #   # The `:app_name` matches this application, since it contains the AOT bundle at `priv/flutter_app`.
    #   # See the doc annotation for `create_child/1` for all valid options.
    # ]

    [
      {CanClient.CanNet, []},
      {Delux, [indicators: %{default: %{green: "ACT", red: "PWR"}}]},
      {CanClient.FrameHandler, []},
      NervesFlutterSupport.Flutter.Engine.create_child(
        app_name: :can_client,
        env: launch_env,
        args: flutter_args(target)
      )
    ]
  end

  # The CM5 board's DSI panel is portrait (720x1280) and mounted in landscape.
  defp flutter_args(:citron_cm5), do: ["--rotation=270"]
  defp flutter_args(_target), do: []

  defp get_output_card() do
    Process.sleep(100)

    output =
      connected_card() ||
        Enum.find(Udev.get_cards(), fn card -> Udev.is_output_card?(card) end)

    if is_nil(output) do
      get_output_card()
    else
      output
    end
  end

  # The DRM card that has a connected display, from sysfs entries such as
  # /sys/class/drm/card0-DSI-2/status. The udev "gpu-card" check above only
  # matches the vc4 card used for HDMI. On the CM5 board the DSI panel is on
  # its own card (drm-rp1-dsi), so that check never matches.
  defp connected_card() do
    case File.ls("/sys/class/drm") do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.find_value(fn name ->
          with [card, _connector] <- String.split(name, "-", parts: 2),
               {:ok, status} <- File.read("/sys/class/drm/#{name}/status"),
               "connected" <- String.trim(status) do
            card
          else
            _ -> nil
          end
        end)

      _ ->
        nil
    end
  end

  def get_vehicle_id() do
    Application.get_env(:can_client, :vehicle_uid)
  end
end
