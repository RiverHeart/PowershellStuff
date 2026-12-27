using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Enumeration;
using System.Runtime.InteropServices;

//region EnumerationOptions shims

// https://learn.microsoft.com/en-us/dotnet/api/system.io.matchtype?view=net-11.0
public enum MatchType {
    Simple,  // Supports basic wildcard patterns (* and ?)
    Win32  // Supports Win32/DOS wildcard patterns (*, ?, <, >, " are wildcards)
}

// https://learn.microsoft.com/en-us/dotnet/api/system.io.enumerationoptions.matchtype?view=net-11.0#system-io-enumerationoptions-matchtype
class EnumerationOptions
{
    public FileAttributes AttributesToSkip { get; set; } = FileAttributes.Hidden;
    public int BufferSize { get; set; }
    public bool RecurseSubdirectories { get; set; }
    public bool IgnoreInaccessible { get; set; }
    public bool MatchCasing { get; set; }
    public bool MatchType { get; set; }
    public int MaxRecursionDepth { get; set; } = Int32.MaxValue;
    public bool RecurseSubdirectories { get; set; } = false;
    public bool ReturnSpecialDirectories { get; set; }
}

//endregion

public class ScanResult {
    public long TotalFilesScanned { get; set; }
    public long TotalDirectoriesScanned { get; set; }
    public List<string> MatchedFiles { get; set; } = new List<string>();
}

public class FileSystemScanner {
    private const int FIND_FIRST_EX_LARGE_FETCH = 2;
    private static readonly IntPtr INVALID_HANDLE_VALUE = new IntPtr(-1);

    private enum FINDEX_INFO_LEVELS {
        FindExInfoBasic = 1  // Basic info level, retrieves only standard attributes and file times
    }
    private enum FINDEX_SEARCH_OPS { FindExSearchNameMatch = 0 }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct WIN32_FIND_DATA {
        public FileAttributes dwFileAttributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftCreationTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftLastAccessTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftLastWriteTime;
        public uint nFileSizeHigh;
        public uint nFileSizeLow;
        public uint dwReserved0;
        public uint dwReserved1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string cFileName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)]
        public string cAlternateFileName;
    }

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr FindFirstFileEx(
        string lpFileName,
        FINDEX_INFO_LEVELS fInfoLevelId,
        out WIN32_FIND_DATA lpFindFileData,
        FINDEX_SEARCH_OPS fSearchOp,
        IntPtr lpSearchFilter,
        int dwAdditionalFlags
    );

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FindClose(IntPtr hFindFile);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool FindNextFile(
        IntPtr hFindFile,
        out WIN32_FIND_DATA lpFindFileData
    );

    // Win32 wildcard matter (supports * and ? identically to DOS/Windows wildcards)
    // Usage avoids regex compilation overhead.
    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode)]
    private static extern bool PathMatchSpec(
        string pszFile,
        string pszSpec
    );

    public FileSystemScanner(
        string directory,
        Func<string, bool> predicate,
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
        bool recurse,
        string[] includes,
        string[] excludes
    ) {
        var result = new ScanResult();
        var dirs = new Stack<string>();
        dirs.Push(path.TrimEnd(Path.DirectorySeparatorChar));

        WIN32_FIND_DATA findData;

        while (dirs.Count > 0) {
            string currentDir = dirs.Pop();

            // Prefix with \\?\ to support paths > 2620 characters on Windows
            string searchPattern = currentDir.StartsWith(@"\\?\")
                ? currentDir
                : @"\\?\" + currentDir + @"\*";

            IntPtr hFind = FindFirstFileEx(
                searchPattern,
                FINDEX_INFO_LEVELS.FindExInfoBasic,
                out findData,
                FINDEX_SEARCH_OPS.FindExSearchNameMatch,
                IntPtr.Zero,
                0
            );

            // Skip inaccessible directories
            if (hFind == INVALID_HANDLE_VALUE) continue;

            try {
                do {
                    string name = findData.cFileName;
                    if (name == "." || name == "..") continue;

                    bool isDir = (findData.dwFileAttributes & FileAttributes.Directory) != 0;
                    if (isDir) {
                        result.TotalDirectoriesScanned++;

                        // Skip reparse points (sylimks/junctions) to avoid infinite loops
                        bool isReparse = (findData.dwFileAttributes & FileAttributes.ReparsePoint) != 0;
                        if (recurse && !isReparse) {
                            dirs.Push(currentDir + @"\" + name);
                        }

                        continue;
                    }

                    result.TotalFilesScanned++;

                    if (includes != null && includes.Length > 0) {
                        bool included = false;
                        for (int i = 0; i < includes.Length; i++) {
                            if (PathMatchSpec(name, includes[i])) {
                                included = true;
                                break;
                            }
                        }
                        if (!included) continue;
                    }

                    if (excludes != null && excludes.Length > 0) {
                        bool excluded = false;
                        for (int i = 0; i < excludes.Length; i++) {
                            if (PathMatchSpec(name, excludes[i])) {
                                excluded = true;
                                break;
                            }
                        }
                        if (excluded) continue;
                    }

                    result.MatchedFiles.Add(currentDir + @"\" + name);

                } while (FindNextFile(hFind, out findData));
            } finally {
                FindClose(hFind);
            }
        }

        return result;
    }
}
