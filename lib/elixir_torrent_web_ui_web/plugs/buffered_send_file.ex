defmodule ElixirTorrentWebUIWeb.Plugs.BufferedSendFile do
  @moduledoc """
  Sends files with ordinary reads and writes instead of `sendfile(2)`.

  The macOS App Sandbox rejects `sendfile` with `eperm`, which leaves every
  static asset and media response with headers and an empty body. When
  `:buffered_send_file` is set, this plug stands in front of the server's
  adapter and replaces only `send_file`.
  """

  @behaviour Plug
  @behaviour Plug.Conn.Adapter

  @server Bandit.Adapter
  @chunk_bytes 1_048_576

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    if Application.get_env(:elixir_torrent_web_ui, :buffered_send_file, false) do
      wrap(conn)
    else
      conn
    end
  end

  # Only the module is swapped: the server reads its own struct back out of the
  # connection after the response, so the payload has to stay as it was.
  @doc false
  @spec wrap(Plug.Conn.t()) :: Plug.Conn.t()
  def wrap(%Plug.Conn{adapter: {@server, payload}} = conn) do
    # A WebSocket upgrade is recognised by the server's own adapter module.
    case Plug.Conn.get_req_header(conn, "upgrade") do
      [] -> %{conn | adapter: {__MODULE__, payload}}
      _ -> conn
    end
  end

  def wrap(conn), do: conn

  @impl Plug.Conn.Adapter
  def send_file(payload, status, headers, path, offset, length) do
    length = if length == :all, do: File.stat!(path).size - offset, else: length

    File.open!(path, [:read, :raw, :binary], fn file ->
      if length <= @chunk_bytes do
        @server.send_resp(payload, status, headers, read(file, offset, length))
      else
        {:ok, body, payload} = @server.send_chunked(payload, status, headers)
        {:ok, body, stream(payload, file, offset, length)}
      end
    end)
  end

  @impl Plug.Conn.Adapter
  defdelegate send_resp(payload, status, headers, body), to: @server
  @impl Plug.Conn.Adapter
  defdelegate send_chunked(payload, status, headers), to: @server
  @impl Plug.Conn.Adapter
  defdelegate chunk(payload, body), to: @server
  @impl Plug.Conn.Adapter
  defdelegate read_req_body(payload, opts), to: @server
  @impl Plug.Conn.Adapter
  defdelegate upgrade(payload, protocol, opts), to: @server
  @impl Plug.Conn.Adapter
  defdelegate push(payload, path, headers), to: @server
  @impl Plug.Conn.Adapter
  defdelegate inform(payload, status, headers), to: @server
  @impl Plug.Conn.Adapter
  defdelegate get_peer_data(payload), to: @server
  @impl Plug.Conn.Adapter
  defdelegate get_sock_data(payload), to: @server
  @impl Plug.Conn.Adapter
  defdelegate get_ssl_data(payload), to: @server
  @impl Plug.Conn.Adapter
  defdelegate get_http_protocol(payload), to: @server

  # Nothing else ends the chunked body: to the server this was one `send_file`.
  defp stream(payload, _file, _offset, 0) do
    case @server.chunk(payload, "") do
      {:ok, _body, payload} -> payload
      {:error, _reason} -> payload
    end
  end

  defp stream(payload, file, offset, left) do
    size = min(left, @chunk_bytes)

    case @server.chunk(payload, read(file, offset, size)) do
      {:ok, _body, payload} -> stream(payload, file, offset + size, left - size)
      # The client went away (a media player seeking, for instance).
      {:error, _reason} -> payload
    end
  end

  defp read(_file, _offset, 0), do: ""

  defp read(file, offset, length) do
    {:ok, data} = :file.pread(file, offset, length)
    data
  end
end
