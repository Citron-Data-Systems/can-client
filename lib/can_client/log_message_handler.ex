defmodule CanClient.LogMessageHandler do
  alias CanClient.LogMessageForwarder
  require Logger
  # Client API
  def attach do
    :ok = :logger.add_handler(:log_forwarder, __MODULE__, %{})
  end

  def detach do
    :logger.remove_handler(:log_forwarder)
  end

  # gen_event callbacks
  def init(config) do
    {:ok, config}
  end

  def log(event, _config) do
    try do
      message = Logger.Formatter.format_event(event, 2048)
      {m, f, a} = event.meta.mfa

      bundle = %{
        meta:
          event.meta
          |> Map.take([:line, :time])
          |> Map.put(:pid, inspect(event.meta.pid))
          |> Map.put(:level, event.level)
          |> Map.put(:mfa, %{m: m, f: inspect(f), a: a}),
        # |> Map.put(:file, to_string(event.meta.file)),
        message: IO.chardata_to_string(message)
      }

      LogMessageForwarder.forward(bundle)

      # Under no circumstance should the handler detach - if we miss log messages
      # then whatever
    rescue
      e ->
        Logger.error(inspect(e))
        :ok
    catch
      :exit, e ->
        Logger.error(inspect(e))

        :ok
    end

    :ok
  end
end
