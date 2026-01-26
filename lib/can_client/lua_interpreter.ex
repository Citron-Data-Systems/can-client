defmodule CanClient.LuaInterpreter do
  use GenServer
  alias CanClient.LuaRunner
  require Logger

  defmodule API do
    use Lua.API
    alias CanClient.FrameHandler.WorldStateWriter.StateHolder
    alias CanClient.FrameHandler.VehicleMetaChannel

    deflua get_signal(signal_name) do
      case StateHolder.get(signal_name) do
        {:ok, value} -> value
        _ -> nil
      end
    end

    defp signal_loop(owner, callback) do
      receive do
        {StateHolder, k, v} ->
          send(owner, {:on_signal, k, v, callback})
      end

      signal_loop(owner, callback)
    end

    deflua on_signal(signal_name, callback) do
      owner = self()

      spawn_link(fn ->
        StateHolder.sub([signal_name])
        signal_loop(owner, callback)
      end)

      "ok"
    end

    defp dispatch_event(event) do
      StateHolder.pub([
        {
          VehicleMetaChannel.event_virtual_signal(),
          event
        }
      ])
    end

    defp into_level(level) do
      case String.downcase(String.trim(level)) do
        "info" ->
          :INFO

        "warn" ->
          :WARN

        "error" ->
          :ERROR

        _ ->
          :INFO
      end
    end

    deflua show_alert(message, level, time) do
      level =
        into_level(level)

      dispatch_event(%CanClient.EventValue{
        event: {
          :alert_event,
          %CanClient.AlertEvent{
            level: level,
            message: message,
            time_seconds: time
          }
        }
      })

      "ok"
    end

    deflua show_message(message, background_color, text_color, flash, size) do
      dispatch_event(%CanClient.EventValue{
        event: {
          :text_event,
          %CanClient.TextEvent{
            message: message,
            backgroundColor: background_color,
            flash: flash,
            textColor: text_color,
            textSize: size
          }
        }
      })

      "ok"
    end

    deflua log(level, message) do
      case into_level(level) do
        :INFO ->
          Logger.info(message)

        :WARN ->
          Logger.warning(message)

        :ERROR ->
          Logger.error(message)

        _ ->
          Logger.info(message)
      end

      "ok"
    end

    deflua on_tick(interval, callback) do
      send(self(), {:setup_timer, interval, callback})
      "ok"
    end
  end

  defmodule State do
    defstruct [:lua, :timers]
  end

  def start_link(), do: start_link([nil, nil])

  def start_link([name, script]) do
    GenServer.start_link(__MODULE__, [name, script])
  end

  def init([name, script]) do
    lua = Lua.new() |> Lua.load_api(API)
    state = %State{lua: lua, timers: %{}}

    case script do
      nil ->
        {:ok, state}

      script ->
        LuaRunner.register(name)
        Logger.info("Starting script \n--\n#{script}\n--")
        {_res, state} = eval(script, state)
        {:ok, state}
    end
  end

  defp eval(prog, state) do
    {res, lua} =
      try do
        Lua.eval!(state.lua, prog)
      rescue
        e in Lua.RuntimeException ->
          IO.inspect(e)
          raise e
      end

    {res, %State{state | lua: lua}}
  end

  def handle_call({:run, prog}, _, state) do
    {res, state} = eval(prog, state)
    {:reply, res, state}
  end

  def handle_info({:setup_timer, interval, callback}, state) do
    :timer.send_interval(interval, {:tick, callback})
    {:noreply, state}
  end

  def handle_info({:on_signal, key, value, funref}, state) do
    {:ok, _, lua} = Lua.call_function(state.lua, funref, [key, value])
    {:noreply, %State{state | lua: lua}}
  end

  def handle_info({:tick, funref}, state) do
    {:ok, _, lua} = Lua.call_function(state.lua, funref, [])
    {:noreply, %State{state | lua: lua}}
  end

  def handle_cast(:shutdown, state) do
    {:stop, :normal, state}
  end

  def run(pid, prog) do
    GenServer.call(pid, {:run, prog})
  end

  def shutdown(pid) do
    GenServer.cast(pid, :shutdown)
  end
end
