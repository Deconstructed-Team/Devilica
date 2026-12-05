#version 330 core

#ifdef LEGACY
#extension GL_EXT_gpu_shader4 : require
#endif

#import <sodium:include/fog.glsl>
#import <sodium:include/chunk_vertex.glsl>
#import <sodium:include/chunk_matrices.glsl>
#import <sodium:include/chunk_material.glsl>

// Avoid z-fighting between the solid and cutout copies of this program
invariant gl_Position;

out vec4 v_Color;
out vec4 v_RdhFactor;
out vec2 v_QuadCoord;
out vec2 v_TexCoord;

#if defined(USE_FOG) && defined(CHUNK_FADE_IN_DURATION_MS) && CHUNK_FADE_IN_DURATION_MS > 0
out float v_ChunkAgeMs;
#endif

out float v_MaterialMipBias;
#ifdef USE_FRAGMENT_DISCARD
out float v_MaterialAlphaCutoff;
#endif

#if defined(USE_FOG_POSTMODERN)
out float v_SphericalFragDistance;
out float v_CylindricalFragDistance;
#elif defined(USE_FOG)
out float v_FragDistance;
#endif

uniform int u_FogShape;

uniform vec3 u_RegionOffset;

#ifndef CELERITAS_NO_LIGHTMAP
uniform sampler2D u_LightTex; // The light map texture sampler

vec4 _sample_lightmap(sampler2D lightMap, ivec2 uv) {
    return texture(lightMap, clamp(uv / 256.0, vec2(0.5 / 16.0), vec2(15.5 / 16.0)));
}

#ifdef VERT_HAS_a_LightTint
// Devilica: coloured block light tints the block light part of the lightmap only. The lightmap adds sky and block
// light, so the tinted sum against the plain one leaves daylight as it is and shows the colour at night and in caves.
// The tint's alpha is the level of the light the field knows (1.0 for 15). Block light beyond it comes from sources
// the field has no account of and keeps its own colour; one level of slack covers the rounding of both sides.
vec3 _block_light_tint(vec4 field, ivec2 uv) {
    float level = max(float(uv.x) / 16.0, 1.0);
    float known = clamp((field.a * 15.0 + 1.0) / level, 0.0, 1.0);
    vec3 sky = _sample_lightmap(u_LightTex, ivec2(0, uv.y)).rgb;
    vec3 block = _sample_lightmap(u_LightTex, ivec2(uv.x, 0)).rgb;
    // The colour takes the place of the lightmap's own warm hue: tinting that hue again turned dim light red
    vec3 colored = max(block.r, max(block.g, block.b)) * field.rgb;
    vec3 plain = min(sky + block, vec3(1.0));
    vec3 tinted = min(sky + mix(block, colored, known), vec3(1.0));
    return tinted / max(plain, vec3(0.001));
}
#endif
#endif

#if defined(USE_FOG) && defined(CHUNK_FADE_IN_DURATION_MS) && CHUNK_FADE_IN_DURATION_MS > 0
uniform float celeritas_ChunkAges[REGION_SIZE];
#endif

void main() {
    _vert_init();

    // Transform the chunk-local vertex position into world model space
    vec3 translation = u_RegionOffset + _get_draw_translation(_draw_id);
    vec3 position = _vert_position + translation;

#if defined(USE_FOG_POSTMODERN)
    v_SphericalFragDistance = getFragDistance(FOG_SHAPE_SPHERICAL, position);
    v_CylindricalFragDistance = getFragDistance(FOG_SHAPE_CYLINDRICAL, position);
#elif defined(USE_FOG)
    v_FragDistance = getFragDistance(u_FogShape, position);
#endif

    // Transform the vertex position into model-view-projection space
    gl_Position = u_ProjectionMatrix * u_ModelViewMatrix * vec4(position, 1.0);

    // Add the light color to the vertex color, and pass the texture coordinates to the fragment shader
    v_RdhFactor = _vert_rdh_factor * 2.0;
#ifdef CELERITAS_NO_LIGHTMAP
    v_Color = _vert_color;
#else
    vec4 lightColor = _sample_lightmap(u_LightTex, _vert_tex_light_coord);
#ifdef VERT_HAS_a_LightTint
    lightColor.rgb *= _block_light_tint(a_LightTint, _vert_tex_light_coord);
#endif
    v_Color = _vert_color * lightColor;
    v_RdhFactor.rgb *= lightColor.rgb;
#endif
    
    int corner = _vert_corner;
    v_QuadCoord = vec2(corner >= 2 ? 1.0 : 0.0,
            corner == 1 || corner == 2 ? 1.0 : 0.0);
    v_TexCoord = _vert_tex_diffuse_coord;

    v_MaterialMipBias = _material_mip_bias(_material_params);
#ifdef USE_FRAGMENT_DISCARD
    v_MaterialAlphaCutoff = _material_alpha_cutoff(_material_params);
#endif
#if defined(USE_FOG) && defined(CHUNK_FADE_IN_DURATION_MS) && CHUNK_FADE_IN_DURATION_MS > 0
    v_ChunkAgeMs = celeritas_ChunkAges[_draw_id];
#endif
}
