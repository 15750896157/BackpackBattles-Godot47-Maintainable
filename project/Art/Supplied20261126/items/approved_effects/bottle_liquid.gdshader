shader_type canvas_item;

uniform vec2 cavity_center = vec2(0.5);
uniform vec2 cavity_half_size = vec2(0.25);
uniform float angle = 1.5707963;
uniform float levelOffset = 0.0;
uniform float foaminess = 0.0;
uniform vec2 foamOffset = vec2(0.0);
uniform sampler2D gradient : repeat_disable, filter_linear;
uniform sampler2D bubbleNoise : repeat_enable, filter_linear;

void fragment() {
	vec2 direction = vec2(cos(angle), sin(angle));
	float radius = max(dot(abs(direction), cavity_half_size), 0.0001);
	float depth = 0.5 + dot(UV - cavity_center, direction) / (2.0 * radius);
	float wave = (texture(bubbleNoise, (SCREEN_UV - foamOffset) * vec2(8.0, 6.0)).r - 0.5);
	float surface = clamp(-levelOffset, 0.0, 1.0);
	float fill = smoothstep(-0.015, 0.015, depth - surface + wave * min(0.08, foaminess * 0.28));
	fill *= 1.0 - smoothstep(0.92, 1.0, surface);
	vec4 liquid = texture(gradient, vec2(clamp(depth, 0.0, 1.0), 0.5));
	COLOR = vec4(liquid.rgb, COLOR.a * liquid.a * fill);
}
