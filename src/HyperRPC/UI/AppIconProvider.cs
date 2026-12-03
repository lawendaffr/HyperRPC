using System.Reflection;

namespace HyperRPC.UI;

internal static class AppIconProvider
{
    public static Icon LoadAppIcon()
    {
        Assembly asm = Assembly.GetExecutingAssembly();
        string? resName = asm.GetManifestResourceNames()
            .FirstOrDefault(n => n.EndsWith("hyperrpc.ico", StringComparison.OrdinalIgnoreCase));

        if (resName is not null)
        {
            using Stream? stream = asm.GetManifestResourceStream(resName);
            if (stream is not null)
            {
                return new Icon(stream);
            }
        }

        string? exePath = Environment.ProcessPath;
        if (!string.IsNullOrEmpty(exePath) && File.Exists(exePath))
        {
            Icon? extracted = Icon.ExtractAssociatedIcon(exePath);
            if (extracted is not null)
            {
                return extracted;
            }
        }

        return SystemIcons.Application;
    }
}

