using System.Buffers;
using System.Buffers.Binary;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;

namespace HyperRPC.Discord;

/// <summary>
/// Ultra-lightweight Discord IPC named-pipe client (discord-ipc-0..9).
/// Supports dynamic switching between per-application Discord Client IDs without extra dependencies.
/// </summary>
public sealed class DiscordIpcClient : IAsyncDisposable, IDisposable
{
    private const int MaxFrameBytes = 64 * 1024;
    private readonly SemaphoreSlim _ioLock = new(1, 1);

    private NamedPipeClientStream? _pipe;
    private string? _connectedClientId;
    private bool _disposed;

    public bool IsConnected => _pipe is { IsConnected: true };
    public string? ConnectedClientId => _connectedClientId;

    /// <summary>
    /// Encodes a Discord IPC binary frame: [int32 LE opcode][int32 LE length][UTF-8 JSON].
    /// Exposed internally for deterministic unit testing.
    /// </summary>
    internal static byte[] EncodeFrame(DiscordOpcode opcode, ReadOnlySpan<byte> utf8Json)
    {
        byte[] buffer = new byte[8 + utf8Json.Length];
        BinaryPrimitives.WriteInt32LittleEndian(buffer.AsSpan(0, 4), (int)opcode);
        BinaryPrimitives.WriteInt32LittleEndian(buffer.AsSpan(4, 4), utf8Json.Length);
        utf8Json.CopyTo(buffer.AsSpan(8));
        return buffer;
    }

    internal static bool TryDecodeHeader(ReadOnlySpan<byte> header, out DiscordOpcode opcode, out int payloadLength)
    {
        if (header.Length < 8)
        {
            opcode = default;
            payloadLength = 0;
            return false;
        }

        opcode = (DiscordOpcode)BinaryPrimitives.ReadInt32LittleEndian(header[..4]);
        payloadLength = BinaryPrimitives.ReadInt32LittleEndian(header.Slice(4, 4));
        return payloadLength is >= 0 and <= MaxFrameBytes;
    }

    public async Task<bool> SetActivityAsync(
        string clientId,
        int targetPid,
        DiscordActivityPayload activity,
        CancellationToken cancellationToken = default)
    {
        ObjectDisposedException.ThrowIf(_disposed, this);
        if (string.IsNullOrWhiteSpace(clientId))
        {
            return false;
        }

        await _ioLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            // Switch Discord Application Client ID cleanly if needed
            if (!string.Equals(_connectedClientId, clientId, StringComparison.Ordinal) || !IsConnected)
            {
                await DisconnectCoreAsync().ConfigureAwait(false);
                bool connected = await ConnectCoreAsync(clientId, cancellationToken).ConfigureAwait(false);
                if (!connected)
                {
                    return false;
                }
            }

            DiscordFramePayload frame = new(
                Command: "SET_ACTIVITY",
                Args: new DiscordSetActivityArgs(
                    ProcessId: targetPid > 0 ? targetPid : Environment.ProcessId,
                    Activity: activity),
                Nonce: Guid.NewGuid().ToString("N"));

            byte[] jsonBytes = JsonSerializer.SerializeToUtf8Bytes(frame, DiscordRpcJsonContext.Default.DiscordFramePayload);
            bool sent = await WriteAndDrainResponseAsync(DiscordOpcode.Frame, jsonBytes, cancellationToken).ConfigureAwait(false);
            if (!sent)
            {
                await DisconnectCoreAsync().ConfigureAwait(false);
                return false;
            }

            return true;
        }
        finally
        {
            _ioLock.Release();
        }
    }

    public async Task ClearActivityAsync(CancellationToken cancellationToken = default)
    {
        if (_disposed)
        {
            return;
        }

        await _ioLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            if (IsConnected)
            {
                try
                {
                    DiscordFramePayload clearFrame = new(
                        Command: "SET_ACTIVITY",
                        Args: new DiscordSetActivityArgs(Environment.ProcessId, Activity: null),
                        Nonce: Guid.NewGuid().ToString("N"));
                    byte[] jsonBytes = JsonSerializer.SerializeToUtf8Bytes(clearFrame, DiscordRpcJsonContext.Default.DiscordFramePayload);
                    using CancellationTokenSource cts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
                    cts.CancelAfter(TimeSpan.FromMilliseconds(500));
                    await WriteAndDrainResponseAsync(DiscordOpcode.Frame, jsonBytes, cts.Token).ConfigureAwait(false);
                }
                catch
                {
                    // Pipe may already be closed if Discord exited
                }
            }

            await DisconnectCoreAsync().ConfigureAwait(false);
        }
        finally
        {
            _ioLock.Release();
        }
    }

    private async Task<bool> ConnectCoreAsync(string clientId, CancellationToken cancellationToken)
    {
        for (int i = 0; i < 10; i++)
        {
            string pipeName = $"discord-ipc-{i}";
            NamedPipeClientStream candidate = new(
                serverName: ".",
                pipeName: pipeName,
                direction: PipeDirection.InOut,
                options: PipeOptions.Asynchronous);

            try
            {
                await candidate.ConnectAsync(timeout: 250, cancellationToken).ConfigureAwait(false);

                DiscordHandshakePayload handshake = new(Version: 1, ClientId: clientId);
                byte[] handshakeBytes = JsonSerializer.SerializeToUtf8Bytes(
                    handshake,
                    DiscordRpcJsonContext.Default.DiscordHandshakePayload);

                _pipe = candidate;
                bool ready = await WriteAndDrainResponseAsync(DiscordOpcode.Handshake, handshakeBytes, cancellationToken)
                    .ConfigureAwait(false);

                if (ready)
                {
                    _connectedClientId = clientId;
                    return true;
                }

                await DisconnectCoreAsync().ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                await candidate.DisposeAsync().ConfigureAwait(false);
                throw;
            }
            catch
            {
                await candidate.DisposeAsync().ConfigureAwait(false);
                _pipe = null;
            }
        }

        return false;
    }

    private async Task<bool> WriteAndDrainResponseAsync(
        DiscordOpcode opcode,
        byte[] utf8Payload,
        CancellationToken cancellationToken)
    {
        if (_pipe is not { IsConnected: true } pipe)
        {
            return false;
        }

        try
        {
            byte[] packet = EncodeFrame(opcode, utf8Payload);
            await pipe.WriteAsync(packet, cancellationToken).ConfigureAwait(false);
            await pipe.FlushAsync(cancellationToken).ConfigureAwait(false);

            using CancellationTokenSource readCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            readCts.CancelAfter(TimeSpan.FromSeconds(2));

            while (true)
            {
                (DiscordOpcode replyOpcode, byte[]? replyBytes) = await ReadFrameCoreAsync(pipe, readCts.Token).ConfigureAwait(false);
                if (replyBytes is null)
                {
                    return false;
                }

                if (replyOpcode == DiscordOpcode.Ping)
                {
                    byte[] pong = EncodeFrame(DiscordOpcode.Pong, replyBytes);
                    await pipe.WriteAsync(pong, readCts.Token).ConfigureAwait(false);
                    await pipe.FlushAsync(readCts.Token).ConfigureAwait(false);
                    continue;
                }

                if (replyOpcode == DiscordOpcode.Close)
                {
                    return false;
                }

                // Check if Discord returned an ERROR event (e.g. invalid client_id)
                string replyJson = Encoding.UTF8.GetString(replyBytes);
                if (replyJson.Contains("\"evt\":\"ERROR\"", StringComparison.OrdinalIgnoreCase))
                {
                    return false;
                }

                return true;
            }
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch
        {
            return false;
        }
    }

    private static async Task<(DiscordOpcode Opcode, byte[]? Payload)> ReadFrameCoreAsync(
        NamedPipeClientStream pipe,
        CancellationToken cancellationToken)
    {
        byte[] header = ArrayPool<byte>.Shared.Rent(8);
        try
        {
            int headerRead = await ReadExactAsync(pipe, header.AsMemory(0, 8), cancellationToken).ConfigureAwait(false);
            if (headerRead < 8 || !TryDecodeHeader(header.AsSpan(0, 8), out DiscordOpcode opcode, out int length))
            {
                return (DiscordOpcode.Close, null);
            }

            byte[] payload = new byte[length];
            if (length > 0)
            {
                int bodyRead = await ReadExactAsync(pipe, payload.AsMemory(0, length), cancellationToken).ConfigureAwait(false);
                if (bodyRead < length)
                {
                    return (DiscordOpcode.Close, null);
                }
            }

            return (opcode, payload);
        }
        finally
        {
            ArrayPool<byte>.Shared.Return(header);
        }
    }

    private static async Task<int> ReadExactAsync(
        Stream stream,
        Memory<byte> destination,
        CancellationToken cancellationToken)
    {
        int total = 0;
        while (total < destination.Length)
        {
            int read = await stream.ReadAsync(destination[total..], cancellationToken).ConfigureAwait(false);
            if (read == 0)
            {
                break;
            }

            total += read;
        }

        return total;
    }

    private async Task DisconnectCoreAsync()
    {
        _connectedClientId = null;
        if (_pipe is not null)
        {
            try
            {
                if (_pipe.IsConnected)
                {
                    byte[] closePacket = EncodeFrame(DiscordOpcode.Close, "{}"u8);
                    await _pipe.WriteAsync(closePacket).ConfigureAwait(false);
                }
            }
            catch
            {
                // Ignore broken pipe errors during teardown
            }

            await _pipe.DisposeAsync().ConfigureAwait(false);
            _pipe = null;
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (_disposed)
        {
            return;
        }

        await ClearActivityAsync().ConfigureAwait(false);
        _disposed = true;
        _ioLock.Dispose();
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        try
        {
            _pipe?.Dispose();
        }
        catch
        {
            // Ignore
        }

        _pipe = null;
        _connectedClientId = null;
        _ioLock.Dispose();
    }
}

