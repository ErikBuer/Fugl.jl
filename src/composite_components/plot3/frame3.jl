"""
Where something sits in a 3D plot's world, and which way it faces: an origin and a rotation whose
columns are the thing's own x, y and z axes written in the coordinates of whatever holds it.

What puts a model and the antennas on it in one scene: a vehicle is placed in the world by its
frame, an antenna on the vehicle by a frame *relative to the vehicle* (`vehicle * mount`), and a
pattern computed in the antenna's own (θ, φ) is drawn turned and moved with it. Compose frames with
`*`; apply one to a point with `frame_point` and to a direction with `frame_direction`.

The convention for `Frame3(; position, yaw, pitch, roll)` is a z-up world with a body's x forward
and y to its left: `yaw` turns about z (positive toward +y, counter-clockwise from above), then
`pitch` about the body's y (positive raises the nose), then `roll` about the body's x (positive
lowers the right side). All in radians.
"""
struct Frame3
    origin::Point3f
    rotation::Mat3f
end

const FRAME3_IDENTITY_ROTATION = Mat3f(1, 0, 0, 0, 1, 0, 0, 0, 1)

"""The frame that changes nothing: what an element without a frame of its own is in."""
const IDENTITY_FRAME = Frame3(Point3f(0, 0, 0), FRAME3_IDENTITY_ROTATION)

function Frame3(; position=Point3f(0, 0, 0), yaw::Real=0, pitch::Real=0, roll::Real=0)::Frame3
    sin_yaw, cos_yaw = sincos(Float32(yaw))
    # Positive pitch raises the nose: in a z-up frame that is a turn of -pitch about y.
    sin_pitch, cos_pitch = sincos(-Float32(pitch))
    sin_roll, cos_roll = sincos(Float32(roll))
    yaw_matrix = Mat3f(cos_yaw, sin_yaw, 0, -sin_yaw, cos_yaw, 0, 0, 0, 1)
    pitch_matrix = Mat3f(cos_pitch, 0, -sin_pitch, 0, 1, 0, sin_pitch, 0, cos_pitch)
    roll_matrix = Mat3f(1, 0, 0, 0, cos_roll, sin_roll, 0, -sin_roll, cos_roll)
    return Frame3(Point3f(position...), yaw_matrix * pitch_matrix * roll_matrix)
end

"""A frame from an origin and any 3×3 rotation (its columns the frame's axes)."""
Frame3(position, rotation::AbstractMatrix{<:Real}) = Frame3(Point3f(position...), Mat3f(rotation))

"""`outer * inner`: `inner` given relative to `outer`, as a frame in `outer`'s parent."""
Base.:*(outer::Frame3, inner::Frame3)::Frame3 =
    Frame3(frame_point(outer, inner.origin), outer.rotation * inner.rotation)

"""A point given in `frame`'s own coordinates, in its parent's."""
frame_point(frame::Frame3, point)::Point3f =
    Point3f(frame.origin + frame.rotation * Vec3f(point[1], point[2], point[3]))

"""A direction given in `frame`'s own coordinates, in its parent's — turned, not moved."""
frame_direction(frame::Frame3, direction)::Vec3f =
    frame.rotation * Vec3f(direction[1], direction[2], direction[3])

"""
Points given in `frame`'s coordinates, in its parent's: `points` itself when the frame is the
identity — the usual case, and then nothing is copied.
"""
frame_points(frame::Frame3, points::Vector{Point3f})::Vector{Point3f} =
    is_identity(frame) ? points : [frame_point(frame, point) for point in points]

is_identity(frame::Frame3)::Bool =
    frame.origin == Point3f(0, 0, 0) && frame.rotation == FRAME3_IDENTITY_ROTATION
