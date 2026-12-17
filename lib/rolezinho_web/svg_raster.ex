defmodule RolezinhoWeb.SvgRaster do
  @moduledoc """
  Rasterizes the server-drawn images (the link-preview card and the lineup
  image) from SVG.

  SVG goes to PNG with `resvg`, using the Inter TTFs under `priv/og_fonts` —
  the `.woff2` files the site uses are not loadable here. JPEG goes through
  `vix` (libvips), since resvg only writes PNG.
  """

  @doc "Rasterizes an SVG document to PNG bytes."
  @spec to_png(String.t()) :: {:ok, binary()} | {:error, term()}
  def to_png(svg) when is_binary(svg) do
    case Resvg.svg_string_to_png_buffer(svg, resources_dir: fonts_dir(), fontdb: fontdb()) do
      {:ok, bytes} -> {:ok, IO.iodata_to_binary(bytes)}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Rasterizes an SVG document to JPEG bytes. Chroma subsampling is off so the
  orange text keeps sharp edges.
  """
  @spec to_jpeg(String.t()) :: {:ok, binary()} | {:error, term()}
  def to_jpeg(svg) when is_binary(svg) do
    with {:ok, png} <- to_png(svg),
         {:ok, image} <- Vix.Vips.Image.new_from_buffer(png) do
      Vix.Vips.Image.write_to_buffer(image, ".jpg[Q=90,subsample-mode=off,strip]")
    end
  end

  @doc """
  Escapes text for an SVG text node or attribute, dropping the control
  characters XML does not allow.
  """
  @spec escape(String.t()) :: String.t()
  def escape(content) do
    content
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F]/u, "")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end

  defp fonts_dir, do: Application.app_dir(:rolezinho, "priv/og_fonts")

  # Loading the TTFs costs a few milliseconds; the handle is reusable.
  defp fontdb do
    case :persistent_term.get({__MODULE__, :fontdb}, nil) do
      nil ->
        {:ok, db} = Resvg.init_fontdb(font_dirs: [fonts_dir()], skip_system_fonts: true)
        :persistent_term.put({__MODULE__, :fontdb}, db)
        db

      db ->
        db
    end
  end
end
