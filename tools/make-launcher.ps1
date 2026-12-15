# 生成外层启动器 QuotaChecker.exe（放在包根目录，启动 app\QuotaChecker.exe）
#
# 为什么不是 .lnk：IShellLink 保存时会把目标转成本机绝对路径（PIDL），
# 相对路径不会被持久化——压缩包解压到别的目录/别的机器后快捷方式必然失效。
#
# 启动器信息：
#   - 双击后启动 app\QuotaChecker.exe（按自身所在目录定位，整包移动有效）
#   - /target:winexe 无控制台黑框，带程序图标
#   - 带完整版本信息与 asInvoker 清单（避免被杀软当成「无信息的加载器」）
#   - 用 Windows 自带的 .NET Framework 4 C# 编译器编译，目标机器无需安装运行时
#
# 用法：powershell -ExecutionPolicy Bypass -File tools\make-launcher.ps1 `
#           -BaseDir <包根目录> [-IcoPath <app.ico>] [-Version 1.5.4]

param(
    [Parameter(Mandatory = $true)][string]$BaseDir,
    [string]$IcoPath = '',
    [string]$Version = '1.0.0'
)

$ErrorActionPreference = 'Stop'

$cscCandidates = @(
    "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
    "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)
$csc = $cscCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) { throw '找不到 .NET Framework 的 csc.exe（Windows 10/11 应自带）。' }

$root = if ([System.IO.Path]::IsPathRooted($BaseDir)) { $BaseDir } else { Join-Path (Get-Location) $BaseDir }
if (-not (Test-Path (Join-Path $root 'app\QuotaChecker.exe'))) {
    throw "找不到 $root\app\QuotaChecker.exe，请先组装 app 目录"
}

# 版本号补齐为四段，供程序集版本使用
$verParts = @($Version.Split('.'))
while ($verParts.Count -lt 4) { $verParts += '0' }
$ver4 = ($verParts[0..3] -join '.')

$source = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("QuotaChecker")]
[assembly: System.Reflection.AssemblyProduct("QuotaChecker")]
[assembly: System.Reflection.AssemblyCompany("QuotaChecker")]
[assembly: System.Reflection.AssemblyDescription("QuotaChecker 便携版启动器")]
[assembly: System.Reflection.AssemblyCopyright("QuotaChecker")]
[assembly: System.Reflection.AssemblyVersion("__VER4__")]
[assembly: System.Reflection.AssemblyFileVersion("__VER4__")]
[assembly: System.Reflection.AssemblyInformationalVersion("__VER__")]

internal static class Launcher
{
    [STAThread]
    private static int Main()
    {
        string baseDir = AppDomain.CurrentDomain.BaseDirectory;
        string target = Path.Combine(baseDir, "app", "QuotaChecker.exe");

        if (!File.Exists(target))
        {
            MessageBox.Show(
                "未找到程序文件：\n" + target +
                "\n\n请保持启动器与 app 文件夹在同一目录（整个文件夹一起移动）。",
                "QuotaChecker", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }

        var start = new ProcessStartInfo
        {
            FileName = target,
            WorkingDirectory = Path.GetDirectoryName(target),
            UseShellExecute = true,
        };

        try
        {
            Process.Start(start);
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("启动失败：" + ex.Message, "QuotaChecker", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
'@
$source = $source.Replace('__VER4__', $ver4).Replace('__VER__', $Version)

$manifest = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.0.0.0" name="QuotaChecker.Launcher" type="win32" />
  <description>QuotaChecker</description>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="asInvoker" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
    </application>
  </compatibility>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">permonitorv2,permonitor</dpiAwareness>
    </windowsSettings>
  </application>
</assembly>
'@

$token = [guid]::NewGuid().ToString('N').Substring(0, 8)
$srcFile = Join-Path $env:TEMP "qc-launcher-$token.cs"
$manifestFile = Join-Path $env:TEMP "qc-launcher-$token.manifest"
[System.IO.File]::WriteAllText($srcFile, $source, (New-Object System.Text.UTF8Encoding($true)))
[System.IO.File]::WriteAllText($manifestFile, $manifest, (New-Object System.Text.UTF8Encoding($true)))

$outExe = Join-Path $root 'QuotaChecker.exe'
$cscArgs = @(
    '/nologo', '/target:winexe', '/platform:anycpu', '/optimize+',
    '/r:System.dll', '/r:System.Core.dll', '/r:System.Windows.Forms.dll',
    "/win32manifest:`"$manifestFile`"",
    "/out:`"$outExe`"", "`"$srcFile`""
)
if ($IcoPath -and (Test-Path $IcoPath)) { $cscArgs += "/win32icon:`"$IcoPath`"" }

& $csc @cscArgs 2>&1 | ForEach-Object { Write-Host "    $_" }
Remove-Item $srcFile, $manifestFile -Force -ErrorAction SilentlyContinue

if (-not (Test-Path $outExe)) { throw '启动器编译失败' }

$info = (Get-Item $outExe).VersionInfo
Write-Output "launcher created: $([math]::Round((Get-Item $outExe).Length/1KB,1)) KB, ver=$($info.FileVersion), desc=$($info.FileDescription)"
