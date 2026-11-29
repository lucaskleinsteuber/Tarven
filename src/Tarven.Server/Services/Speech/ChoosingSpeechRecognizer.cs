using Tarven.Server.Services.AiTools;

namespace Tarven.Server.Services.Speech;

/// <summary>
/// The recognizer the owner chose in Settings › Server › Speech Recognition: whisper.cpp beside the
/// server with a downloaded model (also the owner's own model file), or the owner's own speech
/// service in the home network ("speech-own-model-v1"), which gets each stretch of sound as WAV in
/// memory over an OpenAI-compatible "/v1/audio/transcriptions".
/// </summary>
public sealed class ChoosingSpeechRecognizer(WhisperRecognizer whisper, AiServiceSettingsStore settings, OpenAiCompatibleClient client,
    AiHelperHub helpers, SpeechModelStore models) : ISpeechRecognizer
{
    private AiServiceConfiguration Service => settings.Load(AiServiceSettingsStore.Speech);

    private bool OnHelper => !Service.UsesService && helpers.UsesHelper(AiHelperHub.Speech);

    public bool Available => Service.UsesService || OnHelper || whisper.Available;

    /// <summary>The own service and an AI helper bring their own models.</summary>
    public bool NeedsModel => !Service.UsesService && !OnHelper;

    public Task<IReadOnlyList<SpeechWord>> RecognizeAsync(short[] samples, string language, string modelPath, CancellationToken cancellationToken) =>
        RecognizeAsync(samples, language, modelPath, null, null, cancellationToken);

    public async Task<IReadOnlyList<SpeechWord>> RecognizeAsync(short[] samples, string language, string modelPath, Func<bool>? shouldPause,
        Action<bool>? onPausedChanged, CancellationToken cancellationToken)
    {
        var service = Service;
        if (OnHelper)
        {
            // A Mac or Linux PC with Tarven listens; the server only hands it the sound, in memory.
            if (await helpers.WaitForHelperAsync(AiHelperHub.Speech, () => whisper.Available && models.Current is not null, _ => { }, cancellationToken))
                return await helpers.RecognizeAsync(samples, language, cancellationToken);
            return await whisper.RecognizeAsync(samples, language, models.Current!.Value.Path, shouldPause, onPausedChanged, cancellationToken);
        }
        if (!service.UsesService)
            return await whisper.RecognizeAsync(samples, language, modelPath, shouldPause, onPausedChanged, cancellationToken);
        try
        {
            return await client.TranscribeAsync(service.Address!, service.Model, service.ApiKey, WhisperRecognizer.Wav(samples), language, cancellationToken);
        }
        catch (Exception exception) when (exception is HttpRequestException or AiServiceException or System.Text.Json.JsonException
            || (exception is TaskCanceledException && !cancellationToken.IsCancellationRequested))
        {
            throw new SpeechJobException(exception is AiServiceException
                ? "Your speech service couldn't listen: " + exception.Message
                : "Your speech service didn't answer. Check that it runs and is in your home network.");
        }
    }
}
