using System;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace CursorHalo.Windows;

internal sealed class SettingsStore(string path)
{
    private const string Format = "CursorHalo.Windows";
    private const int Version = 1;
    private const int MaxBytes = 1024 * 1024;
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        WriteIndented = true,
        RespectNullableAnnotations = true,
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase, allowIntegerValues: false) }
    };

    internal static SettingsStore ForCurrentUser() =>
        new(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "CursorHalo", "settings.json"));

    internal AppSettings Load()
    {
        try { return Read(path); }
        catch (FileNotFoundException) { return new AppSettings(); }
        catch (DirectoryNotFoundException) { return new AppSettings(); }
    }

    internal void Save(AppSettings settings) => Write(path, settings);

    internal static AppSettings Read(string file)
    {
        using FileStream stream = File.OpenRead(file);
        if (stream.Length > MaxBytes)
            throw new InvalidDataException("The settings file exceeds 1 MB.");
        var document = JsonSerializer.Deserialize<Document>(stream, Options);
        if (document is null || document.Format != Format || document.Version != Version)
            throw new InvalidDataException("Choose a Cursor Halo for Windows settings file with schema version 1.");
        document.Settings.Validate();
        return document.Settings;
    }

    internal static void Write(string file, AppSettings settings)
    {
        settings.Validate();
        string directory = Path.GetDirectoryName(Path.GetFullPath(file))!;
        Directory.CreateDirectory(directory);
        string temporary = Path.Combine(directory, $".cursor-halo-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var output = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                JsonSerializer.Serialize(output, new Document(Format, Version, settings), Options);
                output.Flush(flushToDisk: true);
            }
            File.Move(temporary, file, overwrite: true);
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    private sealed record Document(string Format, int Version, [property: JsonRequired] AppSettings Settings);
}
