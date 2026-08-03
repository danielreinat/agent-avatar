defmodule AgentAvatar.AvatarGeometryTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.AvatarGeometry

  test "draws the avatar smaller than the design canvas" do
    assert AvatarGeometry.scale() > 0.0
    assert AvatarGeometry.scale() < 1.0
  end

  test "anchors the scaling at the bottom center of the 260x270 canvas" do
    assert {130, 268} = AvatarGeometry.anchor()
  end

  test "leaves the anchor itself in place" do
    assert AvatarGeometry.point(AvatarGeometry.anchor()) == AvatarGeometry.anchor()
  end

  test "pulls every point towards the anchor by the scaling factor" do
    {anchor_x, anchor_y} = AvatarGeometry.anchor()
    scale = AvatarGeometry.scale()

    assert AvatarGeometry.point({30, 68}) ==
             {round(anchor_x + (30 - anchor_x) * scale),
              round(anchor_y + (68 - anchor_y) * scale)}
  end

  test "keeps the robot standing on the bottom edge" do
    assert {_x, 268} = AvatarGeometry.point({74, 268})
  end

  test "scales every vertex of a polygon" do
    points = [{80, 137}, {180, 137}, {130, 268}]

    assert AvatarGeometry.points(points) == Enum.map(points, &AvatarGeometry.point/1)
  end

  test "keeps rectangle corners consistent with point/1" do
    {left, top, width, height} = AvatarGeometry.rect({73, 153, 16, 27})

    assert {left, top} == AvatarGeometry.point({73, 153})
    assert {left + width, top + height} == AvatarGeometry.point({73 + 16, 153 + 27})
  end

  test "shrinks rectangles without inverting them" do
    {_left, _top, width, height} = AvatarGeometry.rect({8, 5, 224, 118})

    assert width > 0 and width < 224
    assert height > 0 and height < 118
  end

  test "scales standalone lengths" do
    assert AvatarGeometry.size(18) == round(18 * AvatarGeometry.scale())
    assert AvatarGeometry.size(0) == 0
  end
end
