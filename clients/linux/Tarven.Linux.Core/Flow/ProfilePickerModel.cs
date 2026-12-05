using System.Collections.ObjectModel;
using Tarven.Contracts;
using Tarven.Linux.Core.Api;

namespace Tarven.Linux.Core.Flow;

/// <summary>
/// "Who's watching?", as on the Mac: the server's profiles; a profile without a PIN opens at once,
/// others ask for their four- to eight-digit PIN. A server whose profiles were never set up asks
/// for its password and the owner's new PIN first.
/// </summary>
public sealed class ProfilePickerModel : ObservableObject
{
    private readonly AppSession session;
    private bool isLoading;
    private bool isBusy;
    private bool needsSetup;
    private WatchingProfile? selected;
    private string pin = "";
    private string? error;
    private int failedAttempts;

    public ProfilePickerModel(AppSession session) => this.session = session;

    public ObservableCollection<WatchingProfile> Profiles { get; } = [];

    public string ServerName => session.Server?.Name ?? "Tarven";

    public bool IsLoading
    {
        get => isLoading;
        private set => SetProperty(ref isLoading, value);
    }

    public bool IsBusy
    {
        get => isBusy;
        private set => SetProperty(ref isBusy, value);
    }

    /// <summary>The server's profiles were never set up; the owner sets the server password and PIN first.</summary>
    public bool NeedsSetup
    {
        get => needsSetup;
        private set => SetProperty(ref needsSetup, value);
    }

    /// <summary>The profile waiting for its PIN, or null.</summary>
    public WatchingProfile? Selected
    {
        get => selected;
        private set
        {
            if (SetProperty(ref selected, value)) OnPropertyChanged(nameof(IsEnteringPin));
        }
    }

    public bool IsEnteringPin => Selected is not null;

    private bool opensStartingProfile;

    /// <summary>
    /// True while Tarven opens the chosen (or only) profile by itself: the profile choice stays
    /// hidden, so it never flashes before the PIN or the library (owner, 30.11.2026).
    /// </summary>
    public bool OpensStartingProfile
    {
        get => opensStartingProfile;
        private set => SetProperty(ref opensStartingProfile, value);
    }

    public string Pin
    {
        get => pin;
        set => SetProperty(ref pin, new string((value ?? "").Where(char.IsAsciiDigit).Take(8).ToArray()));
    }

    public string? Error
    {
        get => error;
        private set => SetProperty(ref error, value);
    }

    /// <summary>Counts wrong PINs, so the field can shake each time.</summary>
    public int FailedAttempts
    {
        get => failedAttempts;
        private set => SetProperty(ref failedAttempts, value);
    }

    public async Task LoadAsync()
    {
        if (session.Server is not { } server) return;
        IsLoading = true;
        Error = null;
        try
        {
            var response = await session.Api.ProfilesAsync(server, CancellationToken.None);
            await session.RememberWakeOnLanAsync(response.WakeOnLanAddresses, response.Hosting, response.PowerSavingEnabled);
            NeedsSetup = response.ManagementSetupRequired;
            // The profile that opens by itself is decided before the list is shown. A profile the
            // server ended (not the person) opens again when it has no PIN.
            var ended = session.ReopenProfileId;
            session.ReopenProfileId = null;
            var reopen = ended is { } id && !NeedsSetup && Selected is null
                ? response.Profiles.FirstOrDefault(profile => profile.Id == id && !profile.PinProtectionEnabled
                    && !profile.NeedsPinSetup && profile.ClosedUntil is null)
                : null;
            var starting = reopen ?? (!NeedsSetup && !session.StartingProfileOffered && Selected is null
                ? DefaultProfile.Starting(response.Profiles.ToList(), DefaultProfile.Chosen(session.Preferences.Store))
                : null);
            if (!NeedsSetup && Selected is null) session.StartingProfileOffered = true;
            if (starting is not null) OpensStartingProfile = true;
            Profiles.Clear();
            foreach (var profile in response.Profiles) Profiles.Add(profile);
            if (starting is not null)
            {
                IsLoading = false;
                try { await ChooseAsync(starting); }
                finally { OpensStartingProfile = false; }
            }
        }
        catch (TarvenApiException failure)
        {
            if (failure.IsAuthenticationFailure || failure.Code is "device_session_revoked")
            {
                session.HandleSessionFailure(failure);
                return;
            }
            Error = failure.Status == 404 ? "This server is too old for this app. Update Tarven on the server." : failure.Message;
            if (failure.IsServerMoved) session.HandleSessionFailure(failure);
        }
        finally
        {
            IsLoading = false;
        }
    }

    /// <summary>
    /// A profile that still needs a PIN set up on the server cannot be opened here, nor one that screen time
    /// closed until its wake time.
    /// </summary>
    public static bool CanChoose(WatchingProfile profile) => !profile.NeedsPinSetup && profile.ClosedUntil is null;

    public static bool NeedsPin(WatchingProfile profile) =>
        profile.PinProtectionEnabled || profile.Role is UserRole.Owner or UserRole.Admin;

    public async Task ChooseAsync(WatchingProfile profile)
    {
        if (!CanChoose(profile)) return;
        Error = null;
        Pin = "";
        if (NeedsPin(profile))
        {
            Selected = profile;
            return;
        }
        await UnlockAsync(profile, null);
    }

    /// <summary>Whether this PC opens the profile by itself when Tarven starts.</summary>
    public bool IsDefault(WatchingProfile profile) => DefaultProfile.Chosen(session.Preferences.Store).Contains(profile.Id);

    public void SetDefault(WatchingProfile profile, bool isDefault) =>
        DefaultProfile.Set(session.Preferences.Store, profile, isDefault, Profiles);

    public Task SubmitPinAsync() => Selected is { } profile && ProfilePin.IsValid(Pin) ? UnlockAsync(profile, Pin) : Task.CompletedTask;

    public void CancelPin()
    {
        Selected = null;
        Pin = "";
        Error = null;
    }

    /// <summary>Sets up the server's profiles with the server password and the owner's new PIN.</summary>
    /// <summary>True right after this app set up its server: the password the owner just chose is used.</summary>
    public bool KnowsServerPassword => session.FreshServerPassword is not null;

    public async Task SetUpAsync(string password, string newPin, string confirmation)
    {
        if (!ProfilePin.IsValid(newPin))
        {
            Error = "Enter a PIN with four to eight digits.";
            return;
        }
        if (newPin != confirmation)
        {
            Error = "The PINs do not match.";
            return;
        }
        if (session.Server is not { } server) return;
        IsBusy = true;
        Error = null;
        try
        {
            await session.Api.InitializeProfilesAsync(server, session.FreshServerPassword ?? password, newPin, CancellationToken.None);
            session.FreshServerPassword = null;
            await LoadAsync();
            // The owner just chose this PIN: open the owner's profile without asking for it again.
            if (Profiles.FirstOrDefault(profile => profile.Role == UserRole.Owner) is { } owner)
            {
                IsBusy = false;
                await UnlockAsync(owner, newPin);
            }
        }
        catch (TarvenApiException failure)
        {
            Error = failure.Code is "invalid_credentials" or "invalid_password" ? "The server password is not correct." : failure.Message;
        }
        finally
        {
            IsBusy = false;
        }
    }

    private async Task UnlockAsync(WatchingProfile profile, string? enteredPin)
    {
        if (session.Server is not { } server) return;
        IsBusy = true;
        try
        {
            var opened = await session.Api.UnlockProfileAsync(server, profile.Id, enteredPin, CancellationToken.None);
            Selected = null;
            Pin = "";
            session.OpenProfile(opened);
            session.NotifyUnlocked(profile, enteredPin);
        }
        catch (TarvenApiException failure)
        {
            if (failure.Code == "invalid_profile_pin")
            {
                Error = "PIN is incorrect.";
                Pin = "";
                FailedAttempts++;
            }
            else if (failure.IsAuthenticationFailure || failure.Code is "device_session_revoked")
            {
                session.HandleSessionFailure(failure);
            }
            else
            {
                Error = failure.Message;
                if (failure.IsServerMoved) session.HandleSessionFailure(failure);
            }
        }
        finally
        {
            IsBusy = false;
        }
    }
}
