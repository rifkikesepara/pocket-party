shader_type canvas_item;
render_mode unshaded;

float border(float d,float w) {return 1.0-smoothstep(w,w+0.003,abs(d));}

void fragment(){
	vec2 p=UV*2.0-1.0;
	float r=length(p*vec2(0.86,1.08));
	float grain=fract(sin(dot(floor(UV*vec2(410.0,550.0)),vec2(12.9898,78.233)))*43758.5453);
	vec3 felt=mix(vec3(0.036,0.144,0.18),vec3(0.08,0.32,0.34),clamp(1.1-r,0.0,1.0));
	felt+=0.018*(grain-0.5);
	felt+=vec3(0.09,0.19,0.16)*border(r,0.004)*0.18;
	float track=border(r-0.84,0.003)+border(r-0.89,0.002);
	felt+=vec3(0.14,0.32,0.27)*track*0.45;
	vec2 q=abs(p)-vec2(0.92,0.92);
	float edge=length(max(q,vec2(0)))+min(max(q.x,q.y),0.0)-0.075;
	COLOR=vec4(felt,1.0-smoothstep(-0.004,0.0,edge));
}
