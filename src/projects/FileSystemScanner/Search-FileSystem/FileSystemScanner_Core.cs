using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Enumeration;

public class ScanResult {
    public long TotalFilesScanned { get; set; }
    public long TotalDirectoriesScanned { get; set; }
    public List<string> MatchedFiles { get; set; } = new List<string>();
}

public class FileSystemScanner : FileSystemEnumerator<string> {
    private readonly Func<ReadOnlySpan<char>, bool> _predicate;
    public long TotalFiles { get; private set; }
    public long TotalDirectories { get; private set; }

    public FileSystemScanner(
        string directory,
        Func<ReadOnlySpan<char>, bool> predicate,
        EnumerationOptions options
    )
        : base(directory, options)
    {
        _predicate = predicate;
    }

    protected override bool ShouldIncludeEntry(ref FileSystemEntry entry)
    {
        if (entry.IsDirectory)
        {
            TotalDirectories++;
            return false;
        }

        TotalFiles++;
        return _predicate == null ||  _predicate(entry.FileName);
    }

    protected override string TransformEntry(ref FileSystemEntry entry) {
        return entry.ToFullPath();
    }

    public static ScanResult Scan(
        string path,
        Func<ReadOnlySpan<char>, bool> predicate,
        EnumerationOptions options
    ) {
        var result = new ScanResult();
        using (var scanner = new FileSystemScanner(path, predicate, options)) {
            while (scanner.MoveNext()) {
                result.MatchedFiles.Add(scanner.Current);
            }
            result.TotalFilesScanned = scanner.TotalFiles;
            result.TotalDirectoriesScanned = scanner.TotalDirectories;
        }
        return result;
    }
}
