defmodule ElixirTorrentWebUIWeb.Plugs.BufferedSendFileTest do
  use ExUnit.Case, async: true

  alias ElixirTorrentWebUIWeb.Plugs.BufferedSendFile

  @moduletag :tmp_dir

  # A real server: what broke was how it reads its own state back afterwards.
  defmodule Server do
    @behaviour Plug

    @impl Plug
    def init(path), do: path

    @impl Plug
    def call(conn, path) do
      conn = BufferedSendFile.wrap(conn)

      case Plug.Conn.get_req_header(conn, "x-range") do
        ["1"] -> Plug.Conn.send_file(conn, 206, path, 5, 10)
        [] -> Plug.Conn.send_file(conn, 200, path)
      end
    end
  end

  setup %{tmp_dir: dir} do
    content = :binary.copy("0123456789abcdef", 160_000)
    path = Path.join(dir, "file.bin")
    File.write!(path, content)

    server =
      start_supervised!(
        {Bandit, plug: {Server, path}, port: 0, ip: :loopback, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)

    %{port: port, content: content}
  end

  test "streams a whole large file", %{port: port, content: content} do
    response = request(port, "")

    assert response =~ "HTTP/1.1 200"
    assert response |> dechunk() == content
  end

  test "sends only the requested range", %{port: port, content: content} do
    response = request(port, "x-range: 1\r\n")

    assert response =~ "HTTP/1.1 206"
    assert [_headers, body] = String.split(response, "\r\n\r\n", parts: 2)
    assert body == binary_part(content, 5, 10)
  end

  test "leaves WebSocket upgrades to the server's adapter" do
    conn =
      %Plug.Conn{adapter: {Bandit.Adapter, :state}, req_headers: [{"upgrade", "websocket"}]}

    assert BufferedSendFile.wrap(conn) == conn
  end

  defp request(port, headers) do
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false])

    :ok =
      :gen_tcp.send(socket, "GET / HTTP/1.1\r\nhost: x\r\nconnection: close\r\n#{headers}\r\n")

    receive_all(socket, "")
  end

  defp receive_all(socket, acc) do
    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, data} -> receive_all(socket, acc <> data)
      {:error, :closed} -> acc
    end
  end

  defp dechunk(response) do
    [_headers, body] = String.split(response, "\r\n\r\n", parts: 2)
    dechunk(body, "")
  end

  defp dechunk(data, acc) do
    [size, rest] = String.split(data, "\r\n", parts: 2)

    case String.to_integer(size, 16) do
      0 ->
        acc

      length ->
        <<chunk::binary-size(^length), "\r\n", rest::binary>> = rest
        dechunk(rest, acc <> chunk)
    end
  end
end
