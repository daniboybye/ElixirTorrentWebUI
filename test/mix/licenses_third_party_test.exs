defmodule Mix.Tasks.Licenses.ThirdPartyTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Licenses.ThirdParty

  @moduletag :tmp_dir

  test "lists what the release bundles, with each license", %{tmp_dir: tmp} do
    lib = Path.join(tmp, "lib")

    for directory <- ~w(jason-1.4.5 stdlib-8.0 elixir-1.20.0 elixir_torrent_web_ui-9.9.9) do
      File.mkdir_p!(Path.join(lib, directory))
    end

    output = Path.join(tmp, "licenses.txt")
    ThirdParty.run([lib, output, "3.5.10"])
    text = File.read!(output)

    assert text =~ "jason 1.4.5 (Apache-2.0)"
    assert text =~ "Applications: stdlib 8.0"
    assert text =~ "Applications: elixir 1.20.0"
    assert text =~ "OpenSSL 3.5.10 (Apache-2.0)"
    assert text =~ "TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION"
    assert text =~ "Heroicons"
    refute text =~ "elixir_torrent_web_ui 9.9.9"
  end

  test "stops on a bundled application it cannot license", %{tmp_dir: tmp} do
    lib = Path.join(tmp, "lib")
    File.mkdir_p!(Path.join(lib, "no_such_app-1.0.0"))

    assert_raise Mix.Error, ~r/No source for bundled application no_such_app/, fn ->
      ThirdParty.render(lib, nil)
    end
  end
end
