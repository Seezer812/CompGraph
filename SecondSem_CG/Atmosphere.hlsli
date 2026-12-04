// Near-ground approximation. Coefficients are per metre and the two vertical
// columns are equivalent sea-level lengths, not hard boundaries in the scene.
static const float3 RayleighPerMetre = float3(6.95e-6, 1.18e-5, 2.44e-5);
static const float MiePerMetre = 2.0e-5;
static const float RayleighColumn = 8400.0;
static const float MieColumn = 1250.0;
static const float AerosolG = 0.8;
static const float AtmospherePi = 3.14159265359;

struct AtmosphereMedium
{
    float3 rayleigh;
    float mie;
    float sunAirMass;
    float3 sunlight;
};

float AirMass(float upCosine)
{
    // Continue the horizon haze into empty pixels below the finite terrain.
    float cosine = saturate(upCosine);
    float zenithDegrees = degrees(acos(cosine));
    return rcp(cosine + 0.15 * pow(93.885 - zenithDegrees, -1.253));
}

AtmosphereMedium MakeMedium(float rayleighScale, float mieScale, float sunUp, float3 sunlight)
{
    AtmosphereMedium medium;
    medium.rayleigh = RayleighPerMetre * rayleighScale;
    medium.mie = MiePerMetre * mieScale;
    medium.sunAirMass = AirMass(sunUp);
    medium.sunlight = sunlight;
    return medium;
}

float3 SunlightAt(AtmosphereMedium medium, float rayleighAbove, float mieAbove)
{
    float3 depth = (medium.rayleigh * rayleighAbove + medium.mie * mieAbove) * medium.sunAirMass;
    return medium.sunlight * exp(-depth);
}

float2 ScatteringPhases(float viewSunCosine)
{
    float mu = clamp(viewSunCosine, -1.0, 1.0);
    float rayleigh = 3.0 / (16.0 * AtmospherePi) * (1.0 + mu * mu);
    float g2 = AerosolG * AerosolG;
    float denominator = 1.0 + g2 - 2.0 * AerosolG * mu;
    float mie = (1.0 - g2) / (4.0 * AtmospherePi * denominator * sqrt(denominator));
    return float2(rayleigh, mie);
}

// Exact integral along a homogeneous segment for constant incident sunlight.
// The small-depth limit also handles either or both scattering scales at zero.
float3 CompositeSegment(float3 behind, float3 rayleighDepth, float mieDepth,
                        float2 phases, float3 incidentSunlight)
{
    float3 depth = rayleighDepth + mieDepth;
    float3 transmittance = exp(-depth);
    float3 integral = lerp(1.0 - 0.5 * depth, (1.0 - transmittance) / max(depth, 1e-4),
                           step(1e-4, depth));
    float3 scattered = (rayleighDepth * phases.x + mieDepth * phases.y) * integral;
    return behind * transmittance + incidentSunlight * scattered;
}

float3 SkyRadiance(AtmosphereMedium medium, float3 viewRay, float3 toSun)
{
    float viewAirMass = AirMass(viewRay.y);
    float2 phases = ScatteringPhases(dot(viewRay, toSun));
    // Sample incoming sunlight at the midpoint of each equivalent column.
    float upperColumn = RayleighColumn - MieColumn;
    float3 upper = CompositeSegment(0, medium.rayleigh * (upperColumn * viewAirMass), 0,
        phases, SunlightAt(medium, 0.5 * upperColumn, 0));
    float lowerLength = MieColumn * viewAirMass;
    return CompositeSegment(upper, medium.rayleigh * lowerLength, medium.mie * lowerLength,
        phases, SunlightAt(medium, upperColumn + 0.5 * MieColumn, 0.5 * MieColumn));
}
