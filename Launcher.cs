using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

// Single-file launcher: embeds project-rebrand.ps1 as resource RebrandScript.ps1.
// The directory containing the ORIGINAL exe is treated as the project root.
// Each launch uses its OWN unique work dir (never a shared fixed folder), so an
// earlier elevated run can never block a later normal double-click.
static class Launcher
{
    static string workDir = null;
    static string selfPath = null;
    static void Log(string s)
    {
        try { if (workDir != null) File.AppendAllText(Path.Combine(workDir, "launcher.log"), DateTime.Now.ToString("HH:mm:ss.fff") + " " + s + Environment.NewLine); } catch { }
    }
    static string TryDir(string path)
    {
        try
        {
            Directory.CreateDirectory(path);
            string probe = Path.Combine(path, "probe.tmp");
            File.WriteAllText(probe, "ok");
            File.Delete(probe);
            return path;
        }
        catch { return null; }
    }
    static string ChooseWorkDir()
    {
        string tag = DateTime.Now.ToString("yyyyMMdd_HHmmss") + "_" + Process.GetCurrentProcess().Id;
        string[] candidates = new string[] {
            Path.Combine(Path.GetTempPath(), "rebrand_" + tag),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "RebrandTool", tag),
            Path.Combine(Path.GetDirectoryName(selfPath), ".rebrand_tmp", tag)
        };
        foreach (string c in candidates) { string ok = TryDir(c); if (ok != null) return ok; }
        throw new UnauthorizedAccessException("Cannot create a writable work folder in TEMP, LocalAppData or the project directory.");
    }
    [STAThread]
    static int Main(string[] args)
    {
        selfPath = Assembly.GetExecutingAssembly().Location;
        try { return Run(args); }
        catch (Exception ex)
        {
            try { File.AppendAllText(Path.Combine(Path.GetDirectoryName(selfPath), "rebrand_error.log"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + ex.ToString() + Environment.NewLine); } catch { }
            Log("FATAL " + ex.ToString());
            MessageBox.Show("启动失败 / Startup failed:\n" + ex.Message + "\n\n详情见项目目录 rebrand_error.log 或工作目录 launcher.log", "项目改名工具", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 99;
        }
    }
    static int Run(string[] args)
    {
        string exeDir = Path.GetDirectoryName(selfPath);
        var userArgs = new List<string>();
        bool fromTemp = false;
        string projectRoot = exeDir;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--from-temp") { fromTemp = true; continue; }
            if (args[i] == "--root" && i + 1 < args.Length) { projectRoot = args[++i]; continue; }
            userArgs.Add(args[i]);
        }
        if (fromTemp)
        {
            // The temp copy already lives in a writable per-run work dir; reuse it instead of
            // nesting another .rebrand_tmp subfolder (keeps backup paths short).
            string ownDir = Path.GetDirectoryName(selfPath);
            workDir = TryDir(ownDir);
            if (workDir == null) workDir = ChooseWorkDir();
        }
        else workDir = ChooseWorkDir();
        Log("START self=" + selfPath + " workDir=" + workDir + " root=" + projectRoot + " fromTemp=" + fromTemp);
        // Best-effort cleanup of the legacy shared folder used by older versions.
        try { string legacy = Path.Combine(Path.GetTempPath(), "rebrand_tool"); if (Directory.Exists(legacy)) Directory.Delete(legacy, true); } catch { }
        if (!fromTemp)
        {
            string runExe = Path.Combine(workDir, "rebrand_run.exe");
            File.Copy(selfPath, runExe, true);
            var psi2 = new ProcessStartInfo(runExe);
            string fwd = "--from-temp --root \"" + projectRoot + "\"";
            foreach (string a in userArgs) fwd += " \"" + a + "\"";
            psi2.Arguments = fwd;
            psi2.UseShellExecute = true;
            psi2.WorkingDirectory = projectRoot;
            Process.Start(psi2);
            Log("OK launched temp copy");
            return 0;
        }
        string ps1 = Path.Combine(workDir, "project-rebrand.ps1");
        using (var rs = Assembly.GetExecutingAssembly().GetManifestResourceStream("RebrandScript.ps1"))
        {
            if (rs == null) throw new Exception("Internal error: embedded script missing.");
            using (var fs = File.Create(ps1)) rs.CopyTo(fs);
        }
        Log("OK extracted ps1");
        bool cli = false, hasRoot = false;
        foreach (string a in userArgs)
        {
            if (string.Equals(a, "-Cli", StringComparison.OrdinalIgnoreCase)) cli = true;
            if (string.Equals(a, "-ProjectRoot", StringComparison.OrdinalIgnoreCase)) hasRoot = true;
        }
        var psi = new ProcessStartInfo();
        psi.FileName = "powershell.exe";
        string arg = "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + ps1 + "\"";
        if (!hasRoot) arg += " -ProjectRoot \"" + projectRoot + "\"";
        foreach (string a in userArgs) arg += " \"" + a + "\"";
        psi.Arguments = arg;
        psi.UseShellExecute = false;
        psi.WorkingDirectory = projectRoot;
        psi.EnvironmentVariables["REBRAND_WORKDIR"] = workDir;
        string errLog = Path.Combine(workDir, "gui_err.txt");
        if (!cli) { psi.WindowStyle = ProcessWindowStyle.Hidden; psi.RedirectStandardError = true; }
        else { psi.WindowStyle = ProcessWindowStyle.Normal; }
        var p = Process.Start(psi);
        Log("OK powershell pid=" + p.Id);
        if (!cli) { string err = p.StandardError.ReadToEnd(); File.WriteAllText(errLog, err); }
        p.WaitForExit();
        int code = p.ExitCode;
        Log("powershell exit=" + code);
        if (code == 10)
        {
            string helper = null;
            string[] helpCands = new string[] {
                Path.Combine(Path.GetTempPath(), "rebrand_finish.bat"),
                Path.Combine(Path.GetDirectoryName(projectRoot), "rebrand_finish.bat")
            };
            foreach (string c in helpCands)
            {
                try { if (File.Exists(c) && (DateTime.Now - File.GetLastWriteTime(c)).TotalSeconds < 600) { helper = c; break; } } catch { }
            }
            if (helper != null)
            {
                var h = new ProcessStartInfo("cmd.exe", "/c \"" + helper + "\"");
                h.UseShellExecute = true;
                h.WorkingDirectory = Path.GetDirectoryName(projectRoot);
                Process.Start(h);
            }
            else if (!cli)
            {
                MessageBox.Show("未找到根目录改名助手 rebrand_finish.bat（可能无法写入 TEMP 或项目上级目录）。\n请手动把项目文件夹改成新名字。", "项目改名工具", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            return 0;
        }
        if (code != 0 && !cli)
        {
            string detail = "";
            try { if (File.Exists(errLog)) detail = File.ReadAllText(errLog); } catch { }
            if (detail.Length > 1500) detail = detail.Substring(detail.Length - 1500);
            MessageBox.Show("Exit code " + code + ".\n" + detail, "项目改名工具", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        return code;
    }
}