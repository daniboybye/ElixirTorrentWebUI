defmodule ElixirTorrentWebUIWeb.Plugs.LoopbackOnly do
  @moduledoc """
  Rejects requests that a web page on another site could have made, in the
  desktop app (`config :elixir_torrent_web_ui, loopback_only: true`).

  Listening on 127.0.0.1 keeps other machines out, but not the user's own
  browser, which any site can point at the app:

    * DNS rebinding: a site re-resolves its name to 127.0.0.1 and is then
      same-origin with the app. The `Host` header still carries the site's name.
    * Cross-site POST: a form on any page can post to `/api/*`, which has no
      CSRF token. The browser adds the page's `Origin`.

  The native launchers call the API with a loopback `Host` and no `Origin`.
  WebSockets do not pass through here; `check_origin` covers them.
  """

  @behaviour Plug

  import Plug.Conn

  @loopback_hosts ["127.0.0.1", "localhost", "::1", "[::1]"]

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    if Application.get_env(:elixir_torrent_web_ui, :loopback_only, false) and not local?(conn) do
      halt(send_resp(conn, :forbidden, "Forbidden"))
    else
      conn
    end
  end

  @spec local?(Plug.Conn.t()) :: boolean()
  defp local?(conn) do
    conn.host in @loopback_hosts and
      Enum.all?(get_req_header(conn, "origin"), &(URI.parse(&1).host in @loopback_hosts))
  end
end
