defmodule AgentAvatar.AvatarGeometry do
  @moduledoc """
  Shared geometry for the companion, robot and speech bubble alike.

  The avatar is drawn on a 260x270 px design canvas, the same size as the native
  window. `scale/0` shrinks that drawing around `anchor/0`, the spot where the
  robot stands, so the companion gets smaller without lifting off the bottom
  edge of the screen.

  The same factor is replicated in the other two systems that share these
  coordinates, and all three must be changed together:

    * `assets/css/app.css` → `--avatar-scale`
    * `c_src/avatar_transparency.m` → `kAvatarScale`
  """

  @scale 0.7
  @anchor_x 130
  @anchor_y 268

  @doc "Scaling factor applied to the avatar drawing."
  @spec scale() :: float()
  def scale, do: @scale

  @doc "Fixed point of the scaling, in design coordinates."
  @spec anchor() :: {number(), number()}
  def anchor, do: {@anchor_x, @anchor_y}

  @doc "Scales an `{x, y}` point of the design canvas."
  @spec point({number(), number()}) :: {integer(), integer()}
  def point({x, y}), do: {axis(x, @anchor_x), axis(y, @anchor_y)}

  @doc "Scales a list of points, for polygons."
  @spec points([{number(), number()}]) :: [{integer(), integer()}]
  def points(points), do: Enum.map(points, &point/1)

  @doc """
  Scales an `{x, y, width, height}` rectangle.

  Width and height are derived from the already scaled corners so that the right
  and bottom edges land exactly where `point/1` puts them.
  """
  @spec rect({number(), number(), number(), number()}) ::
          {integer(), integer(), integer(), integer()}
  def rect({x, y, width, height}) do
    {left, top} = point({x, y})
    {right, bottom} = point({x + width, y + height})
    {left, top, right - left, bottom - top}
  end

  @doc "Scales a standalone length, such as a corner radius."
  @spec size(number()) :: integer()
  def size(value), do: round(value * @scale)

  defp axis(value, anchor), do: round(anchor + (value - anchor) * @scale)
end
