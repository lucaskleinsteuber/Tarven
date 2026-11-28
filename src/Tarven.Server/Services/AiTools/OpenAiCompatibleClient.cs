using System.Globalization;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Tarven.Server.Services.Speech;

namespace Tarven.Server.Services.AiTools;

/// <summary>
/// Talks to an OpenAI-compatible service: llama.cpp's server that Tarven starts itself on this
/// computer, or the owner's own (Ollama, LM Studio, llama.cpp, a speech server) in the home network.
/// Every connection goes through <see cref="HomeNetworkGuard"/>. Text and sound are sent in memory
/// and nothing of them is stored.
/// </summary>
public sealed partial class OpenAiCompatibleClient(HttpClient? http = null)
{
    public static readonly TimeSpan RequestTimeout = TimeSpan.FromMinutes(10);
    private readonly HttpClient http = http ?? new HttpClient(HomeNetworkGuard.CreateHandler()) { Timeout = RequestTimeout };
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    /// <summary>"http://host:11434" and "http://host:11434/v1" both lead to "…/v1/&lt;path&gt;".</summary>
    public static Uri Endpoint(Uri address, string path)
    {
        ArgumentNullException.ThrowIfNull(address);
        var root = address.GetLeftPart(UriPartial.Path).TrimEnd('/');
        if (!root.EndsWith("/v1", StringComparison.OrdinalIgnoreCase)) root += "/v1";
        return new Uri(root + "/" + path);
    }

    /// <summary>One answer to a system and a user message, without the model's thinking.</summary>
    public async Task<string> ChatAsync(Uri address, string? model, string? apiKey, string system, string user, CancellationToken cancellationToken)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, Endpoint(address, "chat/completions"))
        {
            Content = JsonContent.Create(new ChatRequest(
                string.IsNullOrWhiteSpace(model) ? "default" : model,
                [new ChatMessage("system", system), new ChatMessage("user", user)],
                Temperature: 0.2,
                Stream: false,
                // Qwen 3.5 thinks aloud unless told not to; llama.cpp passes this to the chat template.
                ChatTemplateKwargs: new Dictionary<string, object> { ["enable_thinking"] = false },
                Think: false), options: JsonOptions),
        };
        Authorize(request, apiKey);
        using var response = await http.SendAsync(request, cancellationToken);
        await EnsureSuccessAsync(response, cancellationToken);
        var answer = await response.Content.ReadFromJsonAsync<ChatResponse>(JsonOptions, cancellationToken);
        var text = answer?.Choices is { Count: > 0 } choices ? choices[0].Message?.Content ?? "" : "";
        return ThinkingPattern().Replace(text, "").Trim();
    }

    /// <summary>The words in one stretch of 16 kHz mono sound, from "/v1/audio/transcriptions" with word times.</summary>
    public async Task<IReadOnlyList<SpeechWord>> TranscribeAsync(Uri address, string? model, string? apiKey, byte[] wav, string language, CancellationToken cancellationToken)
    {
        using var form = new MultipartFormDataContent();
        var audio = new ByteArrayContent(wav);
        audio.Headers.ContentType = new MediaTypeHeaderValue("audio/wav");
        form.Add(audio, "file", "speech.wav");
        form.Add(new StringContent(string.IsNullOrWhiteSpace(model) ? "whisper-1" : model), "model");
        form.Add(new StringContent(language), "language");
        form.Add(new StringContent("verbose_json"), "response_format");
        form.Add(new StringContent("word"), "timestamp_granularities[]");
        form.Add(new StringContent("segment"), "timestamp_granularities[]");
        using var request = new HttpRequestMessage(HttpMethod.Post, Endpoint(address, "audio/transcriptions")) { Content = form };
        Authorize(request, apiKey);
        using var response = await http.SendAsync(request, cancellationToken);
        await EnsureSuccessAsync(response, cancellationToken);
        var answer = await response.Content.ReadFromJsonAsync<TranscriptionResponse>(JsonOptions, cancellationToken);
        return Words(answer);
    }

    /// <summary>Word times when the service gives them; otherwise each segment's words spread over its time.</summary>
    internal static IReadOnlyList<SpeechWord> Words(TranscriptionResponse? answer)
    {
        if (answer?.Words is { Count: > 0 } words)
            return [.. words.Where(word => !string.IsNullOrWhiteSpace(word.Word) && word.End >= word.Start)
                .Select(word => new SpeechWord(word.Word!.Trim(), word.Start, word.End))];
        var result = new List<SpeechWord>();
        foreach (var segment in answer?.Segments ?? [])
        {
            var parts = (segment.Text ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (parts.Length == 0 || segment.End <= segment.Start) continue;
            var step = (segment.End - segment.Start) / parts.Length;
            for (var index = 0; index < parts.Length; index++)
                result.Add(new SpeechWord(parts[index], segment.Start + step * index, segment.Start + step * (index + 1)));
        }
        return result;
    }

    private static void Authorize(HttpRequestMessage request, string? apiKey)
    {
        if (!string.IsNullOrWhiteSpace(apiKey)) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
    }

    private static async Task EnsureSuccessAsync(HttpResponseMessage response, CancellationToken cancellationToken)
    {
        if (response.IsSuccessStatusCode) return;
        // The service's own words can help the owner, but only a short, single line of them.
        var body = await response.Content.ReadAsStringAsync(cancellationToken);
        var line = body.Split('\n', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault()?.Trim() ?? "";
        if (line.Length > 160) line = line[..160];
        throw new AiServiceException(string.Create(CultureInfo.InvariantCulture,
            $"The service answered {(int)response.StatusCode}{(line.Length > 0 ? ": " + line : ".")}"));
    }

    [GeneratedRegex(@"<think>.*?</think>", RegexOptions.Singleline)]
    private static partial Regex ThinkingPattern();

    private sealed record ChatMessage(string Role, string Content);

    private sealed record ChatRequest(
        string Model,
        IReadOnlyList<ChatMessage> Messages,
        double Temperature,
        bool Stream,
        [property: JsonPropertyName("chat_template_kwargs")] IReadOnlyDictionary<string, object>? ChatTemplateKwargs,
        bool? Think);

    private sealed record ChatResponse(IReadOnlyList<ChatChoice>? Choices);

    private sealed record ChatChoice(ChatMessage? Message);

    internal sealed record TranscriptionResponse(IReadOnlyList<TranscribedWord>? Words, IReadOnlyList<TranscribedSegment>? Segments);

    internal sealed record TranscribedWord(string? Word, double Start, double End);

    internal sealed record TranscribedSegment(string? Text, double Start, double End);
}

/// <summary>A service that answered with an error the owner can read.</summary>
public sealed class AiServiceException(string message) : Exception(message);
