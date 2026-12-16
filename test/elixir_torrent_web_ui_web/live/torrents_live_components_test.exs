defmodule ElixirTorrentWebUIWeb.TorrentsLiveComponentsTest do
  use ElixirTorrentWebUIWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias ElixirTorrentWebUI.Engine
  alias ElixirTorrentWebUIWeb.TorrentsLive

  setup do
    ElixirTorrentWebUI.Locale.put("en")
    :ok
  end

  test "renders expanded torrent rows and each media affordance" do
    torrent = torrent_row()

    html =
      render_component(&TorrentsLive.torrent_card/1,
        torrent: torrent,
        expanded: true,
        locale: "en"
      )

    assert html =~ ~s(id="torrent-#{torrent.id}-en")
    assert html =~ ~s(id="torrent-file-play-#{torrent.id}-0")
    assert html =~ ~s(id="torrent-file-image-#{torrent.id}-1")
    assert html =~ ~s(src="/media/#{torrent.id}/1/preview")
    assert html =~ "Remove"
    assert html =~ "Show Folder"
    assert html =~ "Seeding"
  end

  test "renders media, settings, and removal dialogs" do
    player =
      render_component(&TorrentsLive.media_player_modal/1,
        player: %{name: "movie.mp4", src: "/media/id/0"}
      )

    assert player =~ ~s(id="media-player-modal")
    assert player =~ ~s(src="/media/id/0")

    settings =
      render_component(&TorrentsLive.settings_dialog/1,
        open: true,
        locale: "en",
        download_folder: "/tmp/downloads",
        default_handler: %{supported: true, torrent: true, magnet: true},
        languages: [hd(ElixirTorrentWebUI.Languages.list())]
      )

    assert settings =~ ~s(id="settings-dialog")
    assert settings =~ ~s(id="settings-reset-statistics")
    refute settings =~ ~s(id="settings-debug")
    assert settings =~ "/tmp/downloads"
    refute settings =~ ~s(id="settings-default-handler-banner")

    banner =
      render_component(&TorrentsLive.settings_dialog/1,
        open: true,
        locale: "en",
        download_folder: "/tmp/downloads",
        default_handler: %{supported: true, torrent: false, magnet: false},
        languages: [hd(ElixirTorrentWebUI.Languages.list())]
      )

    debug =
      render_component(&TorrentsLive.settings_dialog/1,
        open: true,
        locale: "en",
        download_folder: "/tmp/downloads",
        default_handler: %{supported: true, torrent: true, magnet: true},
        languages: [hd(ElixirTorrentWebUI.Languages.list())],
        debug_tools: true
      )

    assert debug =~ ~s(id="settings-debug")
    assert debug =~ ~s(id="settings-delete-log-files")
    assert debug =~ "Delete log files"

    assert banner =~ ~s(id="settings-default-handler-banner")
    assert banner =~ ~s(id="settings-default-handler-set")
    assert banner =~ "Set as default"

    # The section has to stand out from the rest of the dialog, so it carries
    # the warning accent rather than the dialog's own primary tint.
    assert banner =~ "border-warning/60"
    assert banner =~ "bg-warning/15"
    assert banner =~ "hero-exclamation-triangle"
    refute banner =~ "bg-primary/10"

    removal =
      render_component(&TorrentsLive.remove_torrent_dialog/1,
        dialog: %{id: "id", name: "fixture", hash: <<0::160>>}
      )

    assert removal =~ ~s(id="remove-torrent-dialog")
    assert removal =~ "fixture"
    assert removal =~ "Remove Torrent + Data"
  end

  test "closed report dialog is absent from the initial render" do
    empty_form = %{
      category: nil,
      description: "",
      magnet: nil,
      torrent_summary: nil,
      torrent_context: nil
    }

    html =
      render_component(&TorrentsLive.report_dialog/1,
        open: false,
        form: empty_form,
        uploads: %{report_torrent: %Phoenix.LiveView.UploadConfig{}},
        issue_url: "https://example/issues/new?title=x"
      )

    refute html =~ ~s(id="report-dialog")
  end

  describe "default_handler_prompt/1" do
    test "greets a user whose machine points .torrent files somewhere else" do
      html =
        render_component(&TorrentsLive.default_handler_prompt/1,
          status: %{supported: true, torrent: false, magnet: false},
          dismissed: false
        )

      assert html =~ ~s(id="default-handler-prompt")
      assert html =~ ~s(id="default-handler-prompt-set")
      assert html =~ ~s(id="default-handler-prompt-dismiss")
      assert html =~ "Make ElixirTorrent Web your default torrent app"
      assert html =~ "hero-exclamation-triangle"
    end

    test "still appears when only one of the two handlers is ours" do
      html =
        render_component(&TorrentsLive.default_handler_prompt/1,
          status: %{supported: true, torrent: true, magnet: false},
          dismissed: false
        )

      assert html =~ ~s(id="default-handler-prompt")
    end

    test "stays out of the way once dismissed for the session" do
      html =
        render_component(&TorrentsLive.default_handler_prompt/1,
          status: %{supported: true, torrent: false, magnet: false},
          dismissed: true
        )

      refute html =~ ~s(id="default-handler-prompt")
    end

    test "never nags a user who is already the default" do
      html =
        render_component(&TorrentsLive.default_handler_prompt/1,
          status: %{supported: true, torrent: true, magnet: true},
          dismissed: false
        )

      refute html =~ ~s(id="default-handler-prompt")
    end

    test "stays hidden where the platform cannot answer the question" do
      html =
        render_component(&TorrentsLive.default_handler_prompt/1,
          status: %{supported: false, torrent: nil, magnet: nil},
          dismissed: false
        )

      refute html =~ ~s(id="default-handler-prompt")
    end
  end

  test "offers only .torrent files when magnet links cannot be changed" do
    status = %{supported: true, torrent: false, magnet: false, magnet_settable: false}

    html =
      render_component(&ElixirTorrentWebUIWeb.TorrentsLive.default_handler_prompt/1,
        status: status,
        dismissed: false
      )

    assert html =~ ".torrent files so double-clicking one opens it here."
    refute html =~ "macOS does not let App Store apps change"
    refute html =~ "and magnet links so"
  end

  describe "torrent card status" do
    for {status, icon, tile, bar} <- [
          {"Downloading", "hero-arrow-down-mini", "bg-ui-tint-info", "progress-gradient"},
          {"Seeding", "hero-arrow-up-mini", "bg-ui-tint-ok", "bg-ui-ok"},
          {"Connecting", "hero-signal-mini", "bg-ui-tint-warn", "bg-ui-amber"},
          {"Idle", "hero-minus-mini", "bg-ui-tint", "bg-ui-muted"}
        ] do
      test "#{status} shows its own tile, icon and bar" do
        torrent = %{torrent_row() | status: unquote(status)}
        doc = render_card(torrent)

        tile = LazyHTML.query(doc, "#torrent-status-#{torrent.id}")
        assert LazyHTML.attribute(tile, "class") |> hd() =~ unquote(tile)
        refute LazyHTML.query(tile, ".#{unquote(icon)}") |> Enum.empty?()

        bar = LazyHTML.query(doc, "#torrent-bar-#{torrent.id}")
        assert LazyHTML.attribute(bar, "class") |> hd() =~ unquote(bar)

        assert LazyHTML.text(doc) =~ unquote(status)
        assert LazyHTML.text(LazyHTML.query(doc, "#torrent-percent-#{torrent.id}")) =~ "75.0%"
      end
    end

    test "only Connecting pulses, and only when motion is allowed" do
      connecting = render_card(%{torrent_row() | status: "Connecting"})
      idle = render_card(%{torrent_row() | status: "Idle"})
      id = torrent_row().id

      assert connecting
             |> LazyHTML.query("#torrent-status-#{id}")
             |> LazyHTML.attribute("class")
             |> hd() =~ "motion-safe:animate-pulse"

      refute idle
             |> LazyHTML.query("#torrent-status-#{id}")
             |> LazyHTML.attribute("class")
             |> hd() =~ "animate-pulse"
    end

    test "a seeding card shows size, upload and peers, but no ETA or download speed" do
      torrent = %{torrent_row() | status: "Seeding", eta_seconds: 125}
      doc = render_card(torrent)

      assert Enum.empty?(LazyHTML.query(doc, "#torrent-eta-#{torrent.id}"))
      assert Enum.empty?(LazyHTML.query(doc, "#torrent-down-#{torrent.id}"))
      refute Enum.empty?(LazyHTML.query(doc, "#torrent-up-#{torrent.id}"))
      refute LazyHTML.text(doc) =~ "2m 5s"
      refute LazyHTML.text(doc) =~ "2.93 KB / 3.91 KB"
      assert LazyHTML.text(doc) =~ "3.91 KB"

      bar = LazyHTML.query(doc, "#torrent-bar-#{torrent.id}")
      assert LazyHTML.attribute(bar, "style") |> hd() =~ "width: 100.0%"
    end

    test "a downloading card shows progress, ETA and both speeds" do
      torrent = %{torrent_row() | status: "Downloading", eta_seconds: 125, down_kbps: 4}
      doc = render_card(torrent)

      assert LazyHTML.text(LazyHTML.query(doc, "#torrent-eta-#{torrent.id}")) =~ "2m 5s"
      assert LazyHTML.text(LazyHTML.query(doc, "#torrent-down-#{torrent.id}")) =~ "4 KB/s"
      assert LazyHTML.text(doc) =~ "2.93 KB / 3.91 KB"

      bar = LazyHTML.query(doc, "#torrent-bar-#{torrent.id}")
      assert LazyHTML.attribute(bar, "style") |> hd() =~ "width: 75.0%"
    end

    test "files with nothing to open get a decorative document icon" do
      doc = render_card(torrent_row(), true)
      row = LazyHTML.query(doc, "#torrent-file-#{torrent_row().id}-2")

      refute Enum.empty?(LazyHTML.query(row, "[aria-hidden=true] .hero-document-text"))
    end
  end

  defp render_card(torrent, expanded \\ false) do
    html =
      render_component(&TorrentsLive.torrent_card/1,
        torrent: torrent,
        expanded: expanded,
        locale: "en"
      )

    LazyHTML.from_fragment(html)
  end

  defp torrent_row do
    id = String.duplicate("A", 40)

    %Engine.TorrentRow{
      id: id,
      hash: <<0::160>>,
      name: "Fixture torrent",
      progress: 75.0,
      bytes_downloaded: 3_000,
      bytes_uploaded: 1_000,
      bytes_size: 4_000,
      down_kbps: 0,
      up_kbps: 12.5,
      peers: 3,
      status: "Seeding",
      eta_seconds: nil,
      file_count: 3,
      added_at: ~U[2026-07-29 00:00:00Z],
      files: [
        file_row(0, "movie.mp4", 10.0, false),
        file_row(1, "cover.jpg", 100.0, true),
        file_row(2, "notes.txt", 50.0, false)
      ]
    }
  end

  defp file_row(index, name, progress, complete?) do
    %Engine.FileRow{
      index: index,
      path: "folder/#{name}",
      name: name,
      length: 1_024,
      downloaded: if(complete?, do: 1_024, else: round(1_024 * progress / 100)),
      progress: progress,
      complete?: complete?
    }
  end
end
