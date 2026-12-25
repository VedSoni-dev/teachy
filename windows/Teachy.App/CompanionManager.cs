using System.Drawing;
using Teachy.Engine;
using Teachy.Platform;

namespace Teachy.App;

/// <summary>
/// Central state machine: the Windows port of the macOS CompanionManager core
/// loop for quick on-screen questions:
///
///   PTT press -> record mic -> PTT release -> transcribe -> capture screen with
///   grid -> OpenRouter vision chat (streaming) -> parse [POINT:...] -> speak and
///   point with the overlay cursor -> fade out.
///
/// Typed questions from the panel run the same pipeline without the audio steps.
/// </summary>
public sealed class CompanionManager : IDisposable
{
    private readonly GlobalPushToTalkHook pushToTalkHook = new();
    private readonly MicrophoneRecorder microphoneRecorder = new();
    private readonly MouseOutlineTracker mouseOutlineTracker = new();
    private LocalSpeechSynthesizer? speechSynthesizer;
    private bool hasTriedToCreateSpeechSynthesizer;

    /// <summary>Path the user traced while holding push-to-talk, consumed by the next capture.</summary>
    private IReadOnlyList<Point>? pendingMouseOutline;

    /// <summary>Elements shown to the model this turn, so [POINT:ax:ID] can resolve.</summary>
    private IReadOnlyList<InspectedUiElement> lastInspectedElements = Array.Empty<InspectedUiElement>();

    /// <summary>Text-only conversation memory for follow-up questions (last few turns).</summary>
    private readonly List<CompanionConversationTurn> conversationHistory = new();
    private const int MaximumRememberedConversationTurns = 6;

    private readonly TeachyConfiguration configuration = TeachyConfiguration.Load();

    private OverlayWindow? overlayWindow;
    private PanelWindow? panelWindow;

    private CancellationTokenSource? activeReplyCancellation;
    private bool isHandlingInteraction;

    public bool HasOpenRouterApiKey => configuration.HasOpenRouterApiKey;

    /// <summary>Effective model for the current key: a stored choice, or the low-cost default.</summary>
    public string ChatModelIdentifier =>
        OpenRouterModelOptions.SanitizedModelIdentifier(configuration.ChosenChatModelIdentifier);

    public bool ShowTeachyCursor => configuration.ShowTeachyCursor;

    /// <summary>True while a question is being transcribed, sent, spoken or pointed.</summary>
    public bool IsBusy => isHandlingInteraction;

    public void Start()
    {
        TeachyDataPaths.EnsureDirectoriesExist();

        overlayWindow = new OverlayWindow();
        overlayWindow.Show();
        if (configuration.ShowTeachyCursor)
        {
            overlayWindow.StartFollowingPointer();
        }

        panelWindow = new PanelWindow(this);

        pushToTalkHook.PushToTalkPressed += HandlePushToTalkPressed;
        pushToTalkHook.PushToTalkReleased += HandlePushToTalkReleased;
        try
        {
            pushToTalkHook.Install();
            TeachyLog.Write("PTT: keyboard hook installed.");
        }
        catch (Exception hookError)
        {
            TeachyLog.Write($"PTT: hook install failed: {hookError.GetType().Name}: {hookError.Message}");
            RunOnUiThread(() =>
            {
                overlayWindow?.ShowResponseText("Push-to-talk could not start. You can still type your question in the Teachy panel.");
                overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(8));
            });
        }

        // First run: open the panel so the user can paste their OpenRouter key.
        if (!configuration.HasOpenRouterApiKey)
        {
            RunOnUiThread(ShowPanel);
        }
    }

    // ---- Panel and settings ----

    public void ShowPanel()
    {
        RunOnUiThread(() =>
        {
            if (panelWindow is null)
            {
                return;
            }

            panelWindow.RefreshFromCompanionState();
            panelWindow.Show();
            if (panelWindow.WindowState == System.Windows.WindowState.Minimized)
            {
                panelWindow.WindowState = System.Windows.WindowState.Normal;
            }
            panelWindow.Activate();
            panelWindow.FocusQuestionInput();
        });
    }

    public void TogglePanel()
    {
        RunOnUiThread(() =>
        {
            if (panelWindow is null)
            {
                return;
            }

            if (panelWindow.IsVisible)
            {
                panelWindow.Hide();
            }
            else
            {
                ShowPanel();
            }
        });
    }

    public void QuitApplication()
    {
        RunOnUiThread(() =>
        {
            panelWindow?.CloseForShutdown();
            System.Windows.Application.Current?.Shutdown();
        });
    }

    public void SaveOpenRouterApiKey(string openRouterApiKeyPlaintext)
    {
        configuration.SetOpenRouterApiKey(openRouterApiKeyPlaintext);
        configuration.Save();
        TeachyLog.Write("Config: OpenRouter key saved (not logged).");
    }

    public void SetChosenChatModel(string chosenModelIdentifier)
    {
        configuration.ChosenChatModelIdentifier = chosenModelIdentifier;
        configuration.Save();
        TeachyLog.Write($"Config: model set to {ChatModelIdentifier}.");
    }

    /// <summary>Toggles the always-visible companion cursor ("Show Teachy").</summary>
    public void SetShowTeachyCursor(bool shouldShowTeachyCursor)
    {
        configuration.ShowTeachyCursor = shouldShowTeachyCursor;
        configuration.Save();
        RunOnUiThread(() =>
        {
            if (overlayWindow is null)
            {
                return;
            }

            if (shouldShowTeachyCursor)
            {
                overlayWindow.StartFollowingPointer();
            }
            else
            {
                overlayWindow.StopFollowingPointer();
            }
        });
    }

    // ---- Push-to-talk voice path ----

    private void HandlePushToTalkPressed()
    {
        RunOnUiThread(() =>
        {
            if (isHandlingInteraction)
            {
                return;
            }

            string? microphoneProblem = MicrophoneRecorder.DescribeMicrophoneProblem();
            if (microphoneProblem is not null)
            {
                overlayWindow?.ShowResponseText(microphoneProblem);
                overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(6));
                panelWindow?.SetStatus("Microphone not available.");
                return;
            }

            StopSpeaking();
            microphoneRecorder.StartRecording();
            mouseOutlineTracker.StartTracking();
            overlayWindow?.ShowListeningState();
            panelWindow?.SetStatus("Listening... release Ctrl+Alt to send.");
            TeachyLog.Write("PTT: pressed.");
        });
    }

    private void HandlePushToTalkReleased()
    {
        RunOnUiThread(() =>
        {
            TeachyLog.Write("PTT: released.");
            byte[]? recordedWavBytes = microphoneRecorder.StopRecordingAndGetWavBytes();
            IReadOnlyList<Point>? releasedMouseOutline = mouseOutlineTracker.StopTrackingAndGetOutline();

            if (isHandlingInteraction)
            {
                // Drop the outline with the ignored press so it cannot leak into a later turn.
                pendingMouseOutline = null;
                return;
            }
            pendingMouseOutline = releasedMouseOutline;

            if (recordedWavBytes is null)
            {
                overlayWindow?.ShowResponseText("That was too short to hear. Hold Ctrl+Alt while you talk, then let go.");
                overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(4));
                panelWindow?.SetStatus("Ready.");
                return;
            }

            overlayWindow?.ShowStatus("Transcribing...");
            panelWindow?.SetStatus("Transcribing...");

            _ = RunCompanionInteractionAsync(async () =>
            {
                TranscriptionResult transcriptionResult =
                    await Task.Run(() => SystemSpeechTranscriber.TranscribeWavAudio(recordedWavBytes));
                if (!transcriptionResult.Succeeded)
                {
                    RunOnUiThread(() =>
                    {
                        overlayWindow?.ShowResponseText(
                            transcriptionResult.FailureMessage ?? "I could not catch that. Try again, or type your question in the Teachy panel.");
                        overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(7));
                        panelWindow?.SetStatus("Ready.");
                    });
                    return null;
                }
                return transcriptionResult.Transcript;
            });
        });
    }

    // ---- Typed question path (panel fallback) ----

    public void HandleTypedQuestion(string typedQuestion)
    {
        RunOnUiThread(() =>
        {
            if (isHandlingInteraction)
            {
                return;
            }

            StopSpeaking();
            pendingMouseOutline = null; // typed questions do not use a stale chalk outline
            overlayWindow?.ShowStatus("Looking at your screen...");
            panelWindow?.SetStatus("Looking at your screen...");
            TeachyLog.Write($"Question: typed ({typedQuestion.Length} characters).");

            _ = RunCompanionInteractionAsync(async () =>
            {
                // The panel was hidden before calling here; give Windows a moment to
                // repaint the app underneath before the screenshot is taken.
                await Task.Delay(150);
                return typedQuestion;
            });
        });
    }

    // ---- Shared pipeline ----

    /// <summary>
    /// Runs one full companion interaction. questionProvider resolves the user's
    /// question (from transcription or typed input); a null result aborts quietly.
    /// </summary>
    private async Task RunCompanionInteractionAsync(Func<Task<string?>> questionProvider)
    {
        isHandlingInteraction = true;
        activeReplyCancellation?.Cancel();
        activeReplyCancellation = new CancellationTokenSource();
        CancellationToken cancellationToken = activeReplyCancellation.Token;

        try
        {
            string? userQuestion = await questionProvider();
            if (userQuestion is null)
            {
                return;
            }

            string? openRouterApiKey = configuration.GetOpenRouterApiKey();
            if (openRouterApiKey is null)
            {
                RunOnUiThread(() =>
                {
                    overlayWindow?.ShowResponseText("Add your OpenRouter API key in the Teachy panel first (click the tray icon).");
                    overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(5));
                    ShowPanel();
                });
                return;
            }

            // Teachy's own panel must not appear in the screenshot or the UI Automation list.
            if (panelWindow is { IsVisible: true })
            {
                panelWindow.Hide();
                await Task.Delay(150);
            }

            // Capture any chalk circle the user traced while asking, then read the real
            // control tree alongside the pixels: pointing at a known element beats
            // guessing a grid cell from the image.
            IReadOnlyList<Point>? mouseOutlineForThisTurn = pendingMouseOutline;
            pendingMouseOutline = null;

            IReadOnlyList<InspectedUiElement> inspectedElements =
                await Task.Run(UiElementInspector.InspectForegroundWindow);
            lastInspectedElements = inspectedElements;

            CapturedScreenshot capturedScreenshot =
                await Task.Run(() => ScreenCaptureUtility.CapturePrimaryScreenWithGrid(mouseOutlineForThisTurn));
            RunOnUiThread(() =>
            {
                overlayWindow?.ShowStatus("Thinking...");
                panelWindow?.SetStatus("Thinking...");
            });
            TeachyLog.Write(
                $"Capture: {capturedScreenshot.WidthInPixels}x{capturedScreenshot.HeightInPixels}, " +
                $"{capturedScreenshot.JpegBytes.Length} bytes, {inspectedElements.Count} UI elements.");

            string? automationElementList = inspectedElements.Count > 0
                ? string.Join("\n", inspectedElements.Select(element => element.ToModelLine()))
                : null;
            string systemPrompt = CompanionPromptBuilder.BuildSystemPrompt(
                capturedScreenshot.WidthInPixels,
                capturedScreenshot.HeightInPixels,
                automationElementList,
                capturedScreenshot.CircledGridCells);

            string resolvedModelIdentifier = OpenRouterModelOptions.ResolvedModelIdentifier(
                ChatModelIdentifier, hasScreenCapture: capturedScreenshot.JpegBytes.Length > 0);
            TeachyLog.Write($"AI: requesting {resolvedModelIdentifier}.");
            var openRouterClient = new OpenRouterClient(openRouterApiKey, resolvedModelIdentifier);

            string fullReplyText = await openRouterClient.StreamCompanionReplyAsync(
                systemPrompt,
                conversationHistory,
                userQuestion,
                capturedScreenshot.JpegBytes,
                onPartialText: partialText => RunOnUiThread(() =>
                {
                    // Stream text into the bubble with tags stripped as they appear.
                    string spokenPartialText = PointTagParser.Parse(partialText).SpokenText;
                    if (!string.IsNullOrWhiteSpace(spokenPartialText))
                    {
                        overlayWindow?.ShowResponseText(spokenPartialText);
                    }
                }),
                cancellationToken);

            ParsedModelReply parsedReply = PointTagParser.Parse(fullReplyText);
            if (string.IsNullOrWhiteSpace(parsedReply.SpokenText))
            {
                throw new InvalidOperationException("The model returned an empty reply.");
            }
            TeachyLog.Write($"AI: reply received ({parsedReply.SpokenText.Length} characters).");

            RememberConversationTurn("user", userQuestion);
            RememberConversationTurn("assistant", parsedReply.SpokenText);

            RunOnUiThread(() =>
            {
                overlayWindow?.ShowResponseText(parsedReply.SpokenText);
                panelWindow?.SetAnswer(parsedReply.SpokenText);
                panelWindow?.SetStatus("Ready.");
                SpeakReply(parsedReply.SpokenText);

                if (parsedReply.PointTag is null)
                {
                    TeachyLog.Write("Point: model reply had no [POINT:...] tag.");
                }
                else
                {
                    Point? pointingTarget = ResolvePointingTarget(parsedReply.PointTag, capturedScreenshot);
                    if (pointingTarget is null)
                    {
                        TeachyLog.Write(
                            $"Point: tag present (ax={parsedReply.PointTag.AutomationElementId}, " +
                            $"cell={parsedReply.PointTag.GridCellIdentifier}, px={parsedReply.PointTag.PixelCoordinate}) " +
                            "but could not resolve to a screen pixel.");
                    }
                    else
                    {
                        TeachyLog.Write($"Point: animating to screen pixel ({pointingTarget.Value.X},{pointingTarget.Value.Y}).");
                        overlayWindow?.AnimatePointingToScreenPixel(pointingTarget.Value);
                    }
                }

                // Rough read-aloud time before the transient fade-out, like the Mac's
                // transient cursor mode: base plus a per-word allowance.
                int wordCount = parsedReply.SpokenText.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length;
                double estimatedSpeechSeconds = Math.Clamp(1.5 + wordCount * 0.38, 3, 30);
                overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(estimatedSpeechSeconds));
            });
        }
        catch (OperationCanceledException)
        {
            // A newer interaction superseded this one; nothing to clean up.
        }
        catch (Exception unexpectedError)
        {
            TeachyLog.Write($"Interaction failed: {unexpectedError.GetType().Name}: {unexpectedError.Message}");
            RunOnUiThread(() =>
            {
                overlayWindow?.ShowResponseText($"Something went wrong: {unexpectedError.Message}");
                overlayWindow?.FadeOutAfterDelay(TimeSpan.FromSeconds(6));
                panelWindow?.SetStatus("Something went wrong.");
            });
        }
        finally
        {
            isHandlingInteraction = false;
        }
    }

    /// <summary>
    /// Resolves a POINT tag to screen pixels: an AX element id wins (exact bounds
    /// from UI Automation), otherwise the grid/pixel math is used.
    /// </summary>
    private Point? ResolvePointingTarget(ParsedPointTag pointTag, CapturedScreenshot capturedScreenshot)
    {
        if (pointTag.AutomationElementId is int automationElementId)
        {
            InspectedUiElement? referencedElement = lastInspectedElements
                .FirstOrDefault(element => element.ElementId == automationElementId);
            if (referencedElement is not null)
            {
                return referencedElement.CenterInScreenPixels;
            }
        }

        return ScreenGridAnnotationUtility.ResolvePointTagToScreenPixel(pointTag, capturedScreenshot);
    }

    private void SpeakReply(string textToSpeak)
    {
        LocalSpeechSynthesizer? currentSpeechSynthesizer = GetSpeechSynthesizer();
        currentSpeechSynthesizer?.SpeakInterruptingCurrentSpeech(textToSpeak);
    }

    private void StopSpeaking()
    {
        speechSynthesizer?.StopSpeaking();
    }

    /// <summary>
    /// Creates the SAPI synthesizer on first use. A PC with no speech voice or no
    /// audio output should still be able to use Teachy with text-only answers.
    /// </summary>
    private LocalSpeechSynthesizer? GetSpeechSynthesizer()
    {
        if (hasTriedToCreateSpeechSynthesizer)
        {
            return speechSynthesizer;
        }

        hasTriedToCreateSpeechSynthesizer = true;
        try
        {
            speechSynthesizer = new LocalSpeechSynthesizer();
        }
        catch (Exception speechError)
        {
            TeachyLog.Write($"Speech: text to speech unavailable, answers will be text only: {speechError.Message}");
            speechSynthesizer = null;
        }
        return speechSynthesizer;
    }

    private void RememberConversationTurn(string role, string text)
    {
        conversationHistory.Add(new CompanionConversationTurn { Role = role, Text = text });
        while (conversationHistory.Count > MaximumRememberedConversationTurns)
        {
            conversationHistory.RemoveAt(0);
        }
    }

    private static void RunOnUiThread(Action uiAction)
    {
        System.Windows.Application? currentApplication = System.Windows.Application.Current;
        if (currentApplication is null)
        {
            return;
        }

        if (currentApplication.Dispatcher.CheckAccess())
        {
            uiAction();
        }
        else
        {
            currentApplication.Dispatcher.BeginInvoke(uiAction);
        }
    }

    public void Dispose()
    {
        activeReplyCancellation?.Cancel();
        pushToTalkHook.Dispose();
        microphoneRecorder.Dispose();
        speechSynthesizer?.Dispose();
    }
}
