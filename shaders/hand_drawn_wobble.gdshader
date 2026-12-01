shader_type canvas_item;

// 2D 手繪繪本風微幅線條抖動 Shader (Line Boil Effect)
// 套用在手繪 PNG 角色或家具 Sprite2D 上，可營造溫暖的手繪動畫感
uniform float wobble_strength : hint_range(0.0, 0.01) = 0.0022;
uniform float frame_rate : hint_range(1.0, 12.0) = 5.0;

void fragment() {
	float stepped_time = floor(TIME * frame_rate);
	vec2 offset = vec2(
		sin(UV.y * 18.0 + stepped_time * 3.1),
		cos(UV.x * 18.0 + stepped_time * 2.7)
	) * wobble_strength;
	COLOR = texture(TEXTURE, UV + offset);
}
