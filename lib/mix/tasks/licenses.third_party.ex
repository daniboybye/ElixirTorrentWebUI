defmodule Mix.Tasks.Licenses.ThirdParty do
  @shortdoc "Writes the licenses of everything a release bundles"
  @moduledoc """
  Writes the third-party licenses file the macOS app ships.

      mix licenses.third_party RELEASE_LIB_DIR OUTPUT [OPENSSL_VERSION]

  The list comes from the applications in the release, so it follows the
  dependencies without being kept by hand.
  """

  use Mix.Task

  @elixir_apps ~w(eex elixir iex logger)
  @apache "priv/licenses/Apache-2.0.txt"
  # C and C++ code compiled into the runtime itself, and the Unicode data behind
  # stdlib. See its README.
  @runtime "priv/licenses/otp"

  # Built into the page's scripts and styles rather than shipped as applications.
  @assets [
    {"Heroicons", "MIT", "Copyright (c) Tailwind Labs, Inc."},
    {"Tailwind CSS", "MIT", "Copyright (c) Tailwind Labs, Inc."},
    {"daisyUI", "MIT", "Copyright (c) 2020 Pouya Saadeghi"},
    {"topbar", "MIT", "Copyright (c) Buu Nguyen"}
  ]

  @mit """
  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE.
  """

  @impl Mix.Task
  def run([lib, output | rest]) do
    File.write!(output, render(lib, List.first(rest)))
  end

  @doc false
  @spec render(Path.t(), String.t() | nil) :: iodata()
  def render(lib, openssl_version) do
    applications =
      lib
      |> File.ls!()
      |> Enum.map(&split_application/1)
      |> Enum.reject(fn {name, _} -> name == "elixir_torrent_web_ui" end)
      |> Enum.sort()

    otp = File.ls!(:code.lib_dir()) |> MapSet.new(&elem(split_application(&1), 0))

    {platform, dependencies} =
      Enum.split_with(applications, fn {name, _} ->
        name in @elixir_apps or MapSet.member?(otp, name)
      end)

    paths = Map.new(Mix.Project.deps_paths(), fn {app, path} -> {Atom.to_string(app), path} end)

    openssl =
      ["OpenSSL", openssl_version]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    [
      "Third-party software in ElixirTorrent\n\n",
      section("Erlang/OTP #{System.otp_release()} (Apache-2.0)", [
        "Copyright Ericsson AB and contributors. https://github.com/erlang/otp\n",
        "Applications: ",
        names(platform, &(&1 not in @elixir_apps))
      ]),
      Enum.map(runtime_components(), &vendored/1),
      section("Elixir #{System.version()} (Apache-2.0)", [
        "Copyright 2012 Plataformatec, 2021 The Elixir Team.\n",
        "Applications: ",
        names(platform, &(&1 in @elixir_apps))
      ]),
      section("#{openssl} (Apache-2.0)", [
        "Copyright The OpenSSL Project Authors. https://www.openssl.org\n"
      ]),
      Enum.map(dependencies, &dependency(&1, paths)),
      Enum.map(@assets, fn {name, license, copyright} ->
        section("#{name} (#{license})", [copyright, "\n"])
      end),
      section("MIT License", [@mit]),
      section("Apache License 2.0", [File.read!(@apache)])
    ]
  end

  defp runtime_components do
    @runtime
    |> File.ls!()
    |> Enum.map(&Path.join(@runtime, &1))
    |> Enum.filter(&File.dir?/1)
    |> Enum.sort()
  end

  # OTP describes what it vendors in `vendor.info`: JSON under `//` comments.
  defp vendored(directory) do
    entries =
      directory
      |> Path.join("vendor.info")
      |> File.read!()
      |> String.replace(~r/^\/\/.*$/m, "")
      |> Jason.decode!()

    about =
      for entry <- entries do
        copyright = entry["copyrightText"]

        [
          "#{entry["name"]} #{entry["versionInfo"]} (#{entry["licenseDeclared"]})\n",
          entry["homepage"],
          "\n",
          if(copyright == "NOASSERTION", do: "", else: [copyright, "\n"])
        ]
      end

    texts =
      for file <-
            directory
            |> File.ls!()
            |> Enum.sort(),
          file != "vendor.info",
          do: ["\n", File.read!(Path.join(directory, file))]

    name = hd(entries)["name"]
    section("#{name}, inside Erlang/OTP", [about, texts])
  end

  # "phoenix_live_view-1.2.16" -> {"phoenix_live_view", "1.2.16"}
  defp split_application(directory) do
    case Regex.run(~r/\A(.+)-(\d[^-]*)\z/, directory) do
      [_, name, version] -> {name, version}
      nil -> {directory, ""}
    end
  end

  defp names(applications, keep?) do
    list = for {name, version} <- applications, keep?.(name), do: "#{name} #{version}"
    [Enum.join(list, ", "), "\n"]
  end

  defp dependency({name, version}, paths) do
    path =
      paths[name] ||
        Mix.raise("No source for bundled application #{name}; its license is unknown")

    texts =
      for file <-
            path
            |> File.ls!()
            |> Enum.sort(),
          String.match?(file, ~r/\A(licen[sc]e|notice|copying)/i),
          do: [File.read!(Path.join(path, file)), "\n"]

    section("#{name} #{version} (#{spdx(path)})", texts)
  end

  defp spdx(path) do
    case :file.consult(Path.join(path, "hex_metadata.config")) do
      {:ok, terms} ->
        terms
        |> Map.new()
        |> Map.get("licenses", [])
        |> Enum.join(", ")

      # A local checkout has no Hex metadata; its license names itself.
      {:error, _} ->
        license_heading(Path.join(path, "LICENSE"))
    end
  end

  defp license_heading(file) do
    case File.read(file) do
      {:ok, text} ->
        text
        |> String.split("\n", parts: 2)
        |> hd()
        |> String.trim()

      {:error, _} ->
        "see its license"
    end
  end

  defp section(title, body), do: [String.duplicate("=", 72), "\n", title, "\n\n", body, "\n"]
end
