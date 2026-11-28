namespace Tarven.Linux.Core.Playback;

/// <summary>
/// How large subtitles are and what is behind them (Settings › Playback), as in the browser and
/// on the Mac. VLC draws them into the picture, so they are options of the VLC instance and apply
/// from the next title. Medium on a transparent background is VLC's own look and adds nothing.
/// </summary>
public sealed record SubtitleAppearance(
    string Size = SubtitleAppearance.Medium,
    string Background = SubtitleAppearance.Transparent,
    string Color = SubtitleAppearance.White,
    string Edge = SubtitleAppearance.Outline,
    string Position = SubtitleAppearance.Bottom)
{
    public const string Small = "small";
    public const string Medium = "medium";
    public const string Large = "large";
    public const string ExtraLarge = "extraLarge";
    public const string Transparent = "transparent";
    public const string SemiTransparent = "semiTransparent";
    public const string Solid = "solid";
    public const string White = "white";
    public const string Yellow = "yellow";
    public const string Outline = "outline";
    public const string Shadow = "shadow";
    public const string NoEdge = "none";
    public const string Bottom = "bottom";
    public const string Raised = "raised";

    public static readonly (string Value, string Label)[] Sizes =
        [(Small, "Small"), (Medium, "Medium"), (Large, "Large"), (ExtraLarge, "Extra Large")];
    public static readonly (string Value, string Label)[] Backgrounds =
        [(Transparent, "Transparent"), (SemiTransparent, "Semi-Transparent"), (Solid, "Solid Black")];
    public static readonly (string Value, string Label)[] Colors = [(White, "White"), (Yellow, "Yellow")];
    public static readonly (string Value, string Label)[] Edges = [(Outline, "Outline"), (Shadow, "Drop Shadow"), (NoEdge, "None")];
    public static readonly (string Value, string Label)[] Positions = [(Bottom, "Bottom"), (Raised, "Raised")];

    public SubtitleAppearance Normalized() => new(
        Pick(Sizes, Size, Medium), Pick(Backgrounds, Background, Transparent), Pick(Colors, Color, White),
        Pick(Edges, Edge, Outline), Pick(Positions, Position, Bottom));

    private static string Pick((string Value, string Label)[] choices, string value, string fallback) =>
        choices.Any(choice => choice.Value == value) ? value : fallback;

    /// <summary>VLC's options for this look; none for VLC's own look, as on the Mac.</summary>
    public IReadOnlyList<string> VlcOptions
    {
        get
        {
            var value = Normalized();
            var options = new List<string>();
            if (value.Size != Medium || value.Background != Transparent)
            {
                var scale = value.Size switch { Small => 70, Large => 140, ExtraLarge => 180, _ => 100 };
                var opacity = value.Background switch { SemiTransparent => 140, Solid => 255, _ => 0 };
                options.AddRange([$"--sub-text-scale={scale}", $"--freetype-background-opacity={opacity}", "--freetype-background-color=0"]);
            }
            if (value.Color == Yellow) options.Add($"--freetype-color={0xFFE34D}");
            if (value.Edge == Shadow)
                options.AddRange(["--freetype-outline-thickness=0", "--freetype-shadow-opacity=255", "--freetype-shadow-distance=0.08"]);
            else if (value.Edge == NoEdge)
                options.AddRange(["--freetype-outline-thickness=0", "--freetype-shadow-opacity=0"]);
            if (value.Position == Raised) options.Add("--sub-margin=110");
            return options;
        }
    }
}
