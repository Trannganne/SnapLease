using Microsoft.AspNetCore.SignalR;

namespace RentalCamera.Api.Notifications;

public sealed class NotificationHub : Hub
{
    public override async Task OnConnectedAsync()
    {
        var accountId = Context.User?.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value;
        if (!string.IsNullOrWhiteSpace(accountId)) await Groups.AddToGroupAsync(Context.ConnectionId, "account:" + accountId);
        await base.OnConnectedAsync();
    }
}
