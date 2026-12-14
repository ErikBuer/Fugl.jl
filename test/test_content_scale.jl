using Test
using Fugl

# The point of an ambient content scale (`src/render_scale.jl`) is that a subtree's *layout* is
# independent of the scale it is drawn at — only rasterization resolution follows the scale. These
# tests pin both halves of that: the stack bookkeeping, and the invariance of the two measurements
# that canvas-embedded plots were previously computing from the wrong resolution (text advance
# widths, and the axis gutters `Plot` derives from them).

@testset "Content scale" begin
    @testset "stack bookkeeping" begin
        Fugl.reset_content_scale!()
        @test Fugl.content_scale() == 1.0f0

        Fugl.with_content_scale(3.0f0) do
            @test Fugl.content_scale() == 3.0f0
            # Nested scales compose the way the geometry does.
            Fugl.with_content_scale(2.0f0) do
                @test Fugl.content_scale() == 6.0f0
            end
            @test Fugl.content_scale() == 3.0f0
        end
        @test Fugl.content_scale() == 1.0f0

        # A throw inside the block must not leave the scale pushed.
        @test_throws ErrorException Fugl.with_content_scale(4.0f0) do
            error("boom")
        end
        @test Fugl.content_scale() == 1.0f0
    end

    @testset "render_scale is the DPI product when nothing is pushed" begin
        dpi = Fugl.create_dpi_scaling_ref()
        Fugl.update_dpi_scaling!(dpi, 800, 600, 800, 600)
        Fugl.set_current_dpi_scaling!(dpi)
        Fugl.reset_content_scale!()

        expected = dpi[].manual_scale * Fugl.get_system_dpi_ratio(dpi)
        @test Fugl.render_scale() == expected

        Fugl.with_content_scale(2.5f0) do
            @test Fugl.render_scale() ≈ expected * 2.5f0
        end
        @test Fugl.render_scale() == expected
    end

    # Glyph measurement packs into the atlas, so these run under `NullBackend` — the CPU side of
    # the atlas works with no GL context, only the texture upload is skipped.
    @testset "text measurement is scale invariant" begin
        Fugl.with_backend(Fugl.NullBackend()) do
        dpi = Fugl.create_dpi_scaling_ref()
        Fugl.update_dpi_scaling!(dpi, 800, 600, 800, 600)
        Fugl.set_current_dpi_scaling!(dpi)
        Fugl.reset_content_scale!()

        font = Fugl.get_default_font()
        # A small font size is the case that used to break: at a low canvas zoom the caller
        # pre-scaled `size_points` down to 1-2, and the advance widths quantized to integers at
        # that pixel size were nowhere near the true proportions. Measured in points, the width
        # must not depend on the scale it happens to be rasterized at.
        for size_points in (6, 12, 24)
            unscaled = Fugl.measure_word_width_cached(font, "Frequency [Hz]", size_points)
            @test unscaled > 0

            for scale in (0.5f0, 2.0f0, 4.0f0)
                scaled = Fugl.with_content_scale(scale) do
                    Fugl.measure_word_width_cached(font, "Frequency [Hz]", size_points)
                end
                # Glyph advances are integer pixels, so agreement is to within the rounding that
                # quantization allows — one pixel per character at the coarser of the two scales.
                tolerance = length("Frequency [Hz]") / min(1.0f0, scale)
                @test isapprox(scaled, unscaled; atol=tolerance)
            end
        end
        end
    end

    @testset "plot axis gutters are scale invariant" begin
        Fugl.with_backend(Fugl.NullBackend()) do
        dpi = Fugl.create_dpi_scaling_ref()
        Fugl.update_dpi_scaling!(dpi, 800, 600, 800, 600)
        Fugl.set_current_dpi_scaling!(dpi)
        Fugl.reset_content_scale!()

        style = Fugl.PlotStyle(x_label="Time [s]", y_label="Frequency [Hz]",
            show_x_label=true, show_y_label=true, label_size_points=12)
        elements = Fugl.AbstractPlotElement[Fugl.LinePlotElement([0.0f0, 10.0f0, 20.0f0]; x_data=[0.0f0, 1.0f0, 2.0f0])]
        plot = Fugl.Plot(elements, style, Fugl.PlotState(), (_) -> nothing)

        unscaled = Fugl.plot_area_insets(plot)

        for scale in (0.5f0, 3.0f0)
            scaled = Fugl.with_content_scale(scale) do
                Fugl.plot_area_insets(plot)
            end
            # The left/right gutters carry a measured tick-label width, so they inherit the same
            # integer-advance quantization as the measurement itself: roughly one pixel per
            # character, worth more points the coarser the scale. Everything else in the inset is
            # exactly scale-independent. Before the ambient scale existed this test could not have
            # been written at all — the caller had to shrink `label_size_points` to fake a zoom,
            # which changed the gutters by a factor, not by a rounding.
            tolerance = max(2.0f0, 6.0f0 / scale)
            for (a, b) in zip(unscaled, scaled)
                @test isapprox(a, b; atol=tolerance)
            end
        end
        end
    end

    @testset "anti-aliasing stays one width in device pixels" begin
        dpi = Fugl.create_dpi_scaling_ref()
        Fugl.update_dpi_scaling!(dpi, 800, 600, 800, 600)
        Fugl.set_current_dpi_scaling!(dpi)
        Fugl.reset_content_scale!()

        # The invariant: whatever the subtree's scale, the band a shader is asked to fade over
        # must come out to the same number of *device pixels*. Expressed in layout units it
        # therefore has to shrink as the scale grows — the opposite of every other length.
        for scale in (0.25f0, 1.0f0, 3.0f0, 8.0f0)
            device_band = Fugl.with_content_scale(scale) do
                Fugl.anti_aliasing_width_points() * Fugl.render_scale()
            end
            @test device_band ≈ Fugl.ANTI_ALIASING_DEVICE_PIXELS[]
        end

        # Deeper zoom must not mean a wider band in layout units.
        wide = Fugl.with_content_scale(1.0f0) do
            Fugl.anti_aliasing_width_points()
        end
        narrow = Fugl.with_content_scale(8.0f0) do
            Fugl.anti_aliasing_width_points()
        end
        @test narrow < wide

        # A style's field is now on/off, not a width: its magnitude must not reach the shader.
        @test Fugl.resolve_anti_aliasing_width(0.0f0) == 0.0f0
        @test Fugl.resolve_anti_aliasing_width(1.0f0) == Fugl.anti_aliasing_width_points()
        @test Fugl.resolve_anti_aliasing_width(37.0f0) == Fugl.anti_aliasing_width_points()

        original = Fugl.ANTI_ALIASING_DEVICE_PIXELS[]
        Fugl.set_anti_aliasing_width!(1.5f0)
        @test Fugl.ANTI_ALIASING_DEVICE_PIXELS[] == 1.5f0
        Fugl.set_anti_aliasing_width!(99.0f0)
        @test Fugl.ANTI_ALIASING_DEVICE_PIXELS[] <= 4.0f0   # clamped, not a blur knob
        Fugl.set_anti_aliasing_width!(original)
    end

    @testset "scaled_projection maps local points onto the parent" begin
        # Parent point space of 100x100 mapped to NDC, subtree at origin (10, 20) at 2x.
        parent = Fugl.get_orthographic_matrix(0.0f0, 100.0f0, 100.0f0, 0.0f0, -1.0f0, 1.0f0)
        local_projection = Fugl.scaled_projection(parent, 10.0f0, 20.0f0, 2.0f0)

        project(matrix, x, y) = (matrix[1, 1] * x + matrix[1, 4], matrix[2, 2] * y + matrix[2, 4])

        # Local (u, v) must land exactly where parent (10 + 2u, 20 + 2v) does.
        for (u, v) in ((0.0f0, 0.0f0), (5.0f0, 7.5f0), (30.0f0, 40.0f0))
            local_ndc = project(local_projection, u, v)
            parent_ndc = project(parent, 10.0f0 + 2.0f0 * u, 20.0f0 + 2.0f0 * v)
            @test local_ndc[1] ≈ parent_ndc[1]
            @test local_ndc[2] ≈ parent_ndc[2]
        end
    end
end
