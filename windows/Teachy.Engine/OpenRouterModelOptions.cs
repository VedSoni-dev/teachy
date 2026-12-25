namespace Teachy.Engine;

/// <summary>One selectable OpenRouter model, ported from the macOS OpenRouterModelOptions.</summary>
public sealed class OpenRouterModelOption
{
    public required string ModelIdentifier { get; init; }
    public required string DisplayName { get; init; }
    public required string Subtitle { get; init; }
    public required bool SupportsVision { get; init; }
}

/// <summary>
/// Curated OpenRouter model list, kept in sync with the macOS
/// OpenRouterModelOptions.swift. Windows v1 uses the user's own OpenRouter key,
/// so the default is the low-cost vision model rather than a premium one.
/// </summary>
public static class OpenRouterModelOptions
{
    /// <summary>The model used until the user picks one. Low cost and vision capable.</summary>
    public const string DefaultModelIdentifier = "google/gemini-2.5-flash";
    public const string VisionFallbackModelIdentifier = "google/gemini-2.5-flash";

    public static readonly IReadOnlyList<OpenRouterModelOption> Models = new[]
    {
        new OpenRouterModelOption
        {
            ModelIdentifier = "google/gemini-2.5-flash",
            DisplayName = "Gemini 2.5 Flash",
            Subtitle = "Vision + tools - low cost default",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "anthropic/claude-sonnet-4.6",
            DisplayName = "Claude Sonnet 4.6",
            Subtitle = "Smartest tutor - higher cost",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "anthropic/claude-haiku-4.5",
            DisplayName = "Claude Haiku 4.5",
            Subtitle = "Fast + sharp",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "google/gemma-4-26b-a4b-it",
            DisplayName = "Gemma 4 26B",
            Subtitle = "Vision + tools - cheaper",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "google/gemini-2.5-flash-lite",
            DisplayName = "Gemini 2.5 Flash Lite",
            Subtitle = "Vision + tools - fast",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "qwen/qwen3-vl-30b-a3b-instruct",
            DisplayName = "Qwen3 VL 30B",
            Subtitle = "Vision + tools",
            SupportsVision = true,
        },
        new OpenRouterModelOption
        {
            ModelIdentifier = "deepseek/deepseek-v4-flash",
            DisplayName = "DeepSeek V4 Flash",
            Subtitle = "Tools only - auto-upgrades for screen",
            SupportsVision = false,
        },
    };

    /// <summary>Returns a known model id, or the default for a stale or unknown stored value.</summary>
    public static string SanitizedModelIdentifier(string? storedModelIdentifier)
    {
        if (storedModelIdentifier is not null
            && Models.Any(modelOption => modelOption.ModelIdentifier == storedModelIdentifier))
        {
            return storedModelIdentifier;
        }
        return DefaultModelIdentifier;
    }

    /// <summary>
    /// Picks a model that can handle the request. A model without vision is
    /// upgraded to the vision fallback when a screenshot is attached.
    /// </summary>
    public static string ResolvedModelIdentifier(string preferredModelIdentifier, bool hasScreenCapture)
    {
        OpenRouterModelOption? knownOption = Models
            .FirstOrDefault(modelOption => modelOption.ModelIdentifier == preferredModelIdentifier);

        if (hasScreenCapture)
        {
            if (knownOption is { SupportsVision: true })
            {
                return knownOption.ModelIdentifier;
            }
            return VisionFallbackModelIdentifier;
        }

        return knownOption?.ModelIdentifier ?? DefaultModelIdentifier;
    }

    public static OpenRouterModelOption OptionForModelIdentifier(string? modelIdentifier) =>
        Models.FirstOrDefault(modelOption => modelOption.ModelIdentifier == modelIdentifier) ?? Models[0];
}
