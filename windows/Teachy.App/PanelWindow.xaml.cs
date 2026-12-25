using System.Windows;
using System.Windows.Navigation;
using Teachy.Engine;

namespace Teachy.App;

/// <summary>
/// The small Teachy panel opened from the tray icon. It holds the OpenRouter
/// key, the model picker, the "Show Teachy" toggle and a typed-question box for
/// when voice input is not available. The overlay bubble shows the answers.
/// </summary>
public partial class PanelWindow : Window
{
    private readonly CompanionManager companionManager;
    private bool isSettingControlsProgrammatically;
    private bool isShuttingDown;

    public PanelWindow(CompanionManager companionManager)
    {
        this.companionManager = companionManager;
        InitializeComponent();
        TrySetWindowIcon();
        Closing += HandleClosing;
        SourceInitialized += (_, _) =>
            Teachy.Platform.ScreenCaptureUtility.ExcludeWindowFromCapture(
                new System.Windows.Interop.WindowInteropHelper(this).Handle);
        if (System.Windows.Application.Current is { } currentApplication)
        {
            // Windows shutdown or logoff should close the panel instead of hiding it.
            currentApplication.SessionEnding += (_, _) => isShuttingDown = true;
        }
        RefreshFromCompanionState();
    }

    private void TrySetWindowIcon()
    {
        try
        {
            string iconPath = Path.Combine(AppContext.BaseDirectory, "Assets", "app-icon-256.png");
            if (File.Exists(iconPath))
            {
                Icon = System.Windows.Media.Imaging.BitmapFrame.Create(new Uri(iconPath));
            }
        }
        catch (Exception iconError)
        {
            Teachy.Platform.TeachyLog.Write($"Panel: could not load window icon: {iconError.Message}");
        }
    }

    private void HandleClosing(object? sender, System.ComponentModel.CancelEventArgs cancelEventArgs)
    {
        if (isShuttingDown)
        {
            return;
        }

        // Closing the window only hides it: Teachy keeps running in the tray.
        cancelEventArgs.Cancel = true;
        Hide();
    }

    public void CloseForShutdown()
    {
        isShuttingDown = true;
        Close();
    }

    public void RefreshFromCompanionState()
    {
        bool hasApiKey = companionManager.HasOpenRouterApiKey;
        ApiKeyStatusText.Text = hasApiKey
            ? "Key saved (encrypted with Windows DPAPI). Paste a new one to replace it."
            : "Paste your OpenRouter API key. It is stored encrypted on this PC.";
        FooterStatusText.Text = hasApiKey
            ? $"Ready. {companionManager.ChatModelIdentifier}"
            : "Add an OpenRouter key to start.";

        isSettingControlsProgrammatically = true;
        ModelPickerComboBox.ItemsSource = OpenRouterModelOptions.Models;
        ModelPickerComboBox.SelectedItem =
            OpenRouterModelOptions.OptionForModelIdentifier(companionManager.ChatModelIdentifier);
        ShowTeachyCursorToggle.IsChecked = companionManager.ShowTeachyCursor;
        isSettingControlsProgrammatically = false;
    }

    public void SetStatus(string statusText)
    {
        FooterStatusText.Text = statusText;
    }

    public void SetAnswer(string answerText)
    {
        AnswerText.Text = answerText;
    }

    public void FocusQuestionInput()
    {
        TypedQuestionInput.Focus();
    }

    private void HandleOpenRouterLink(object sender, RequestNavigateEventArgs requestNavigateEventArgs)
    {
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(requestNavigateEventArgs.Uri.AbsoluteUri)
            {
                UseShellExecute = true,
            });
        }
        catch (Exception openLinkError)
        {
            Teachy.Platform.TeachyLog.Write($"Panel: could not open browser: {openLinkError.Message}");
        }
        requestNavigateEventArgs.Handled = true;
    }

    private void HandleSaveApiKeyClicked(object sender, RoutedEventArgs routedEventArgs)
    {
        string enteredApiKey = OpenRouterApiKeyInput.Password.Trim();
        if (enteredApiKey.Length == 0)
        {
            ApiKeyStatusText.Text = "The key is empty. Paste your OpenRouter key first.";
            return;
        }

        companionManager.SaveOpenRouterApiKey(enteredApiKey);
        OpenRouterApiKeyInput.Clear();
        RefreshFromCompanionState();
    }

    private void HandleModelSelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs selectionChangedEventArgs)
    {
        if (isSettingControlsProgrammatically)
        {
            return;
        }

        if (ModelPickerComboBox.SelectedItem is OpenRouterModelOption selectedModelOption)
        {
            companionManager.SetChosenChatModel(selectedModelOption.ModelIdentifier);
            RefreshFromCompanionState();
        }
    }

    private void HandleShowTeachyCursorChanged(object sender, RoutedEventArgs routedEventArgs)
    {
        if (isSettingControlsProgrammatically)
        {
            return;
        }
        companionManager.SetShowTeachyCursor(ShowTeachyCursorToggle.IsChecked == true);
    }

    private void HandleAskButtonClicked(object sender, RoutedEventArgs routedEventArgs)
    {
        SubmitTypedQuestion();
    }

    private void HandleTypedQuestionKeyDown(object sender, System.Windows.Input.KeyEventArgs keyEventArgs)
    {
        if (keyEventArgs.Key == System.Windows.Input.Key.Enter)
        {
            keyEventArgs.Handled = true;
            SubmitTypedQuestion();
        }
    }

    private void SubmitTypedQuestion()
    {
        string typedQuestion = TypedQuestionInput.Text.Trim();
        if (typedQuestion.Length == 0)
        {
            return;
        }

        if (companionManager.IsBusy)
        {
            FooterStatusText.Text = "Still working on the last question. Try again in a moment.";
            return;
        }

        TypedQuestionInput.Clear();
        Hide(); // get the panel out of the way before the screenshot
        companionManager.HandleTypedQuestion(typedQuestion);
    }

    private void HandleQuitClicked(object sender, RoutedEventArgs routedEventArgs)
    {
        companionManager.QuitApplication();
    }
}
