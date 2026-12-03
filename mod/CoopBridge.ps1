# The Last Caretaker Co-op - TCP bridge. Usage: -Role H (host)  or  -Role C -Ip <host address>
# Optional: -Name <nick>  -Save <slot|none> (host)  -Receive <y|n> (guest)  -Strict (refuse a different game version)
# The launcher passes the password in the COOP_PASSWORD environment variable.
param([ValidateSet('H','C')][string]$Role, [string]$Ip, [int]$Port = 27015, [string]$Password, [string]$Dir = $PSScriptRoot,
  [string]$Name, [string]$Save, [string]$Receive, [switch]$Strict, [string]$SaveRoot = (Join-Path $env:LOCALAPPDATA 'Voyage\Saved\SaveGames'))
$Dir = (Resolve-Path $Dir).Path
if (-not $Role) { $Role = if ((Read-Host '[H]ost or [J]oin?') -match '^[hH]') { 'H' } else { 'C' } }
if ($Role -eq 'C' -and -not $Ip) { $Ip = Read-Host "Host IP address" }
if (-not $Password -and $env:COOP_PASSWORD) { $Password = $env:COOP_PASSWORD }
if (-not $Password) { $Password = Read-Host "Password (the same for both players)" }

# settings remembered between sessions
$cfgFile = Join-Path $Dir 'coop_settings.txt'
$cfg = @{}
if (Test-Path $cfgFile) { Get-Content $cfgFile -Encoding UTF8 | ForEach-Object { $k, $v = $_ -split '=', 2; if ($v) { $cfg[$k] = $v } } }
if (-not $Name) {
  $def = if ($cfg.name) { $cfg.name } elseif ($Role -eq 'H') { 'Player 1' } else { 'Player 2' }
  $Name = Read-Host "Your name in game [$def]"
  if (-not $Name) { $Name = $def }
}
$Name = ($Name -replace '[^\p{L}\p{N} _.\-]', '').Trim(); if ($Name.Length -gt 20) { $Name = $Name.Substring(0, 20) }
if (-not $Name) { $Name = 'Player' }
$cfg.name = $Name
$cfg.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" } | Set-Content $cfgFile -Encoding UTF8

# the fingerprints of the mod and of the game must match on both PCs
function Get-ModVersion {
  foreach ($m in 'LastCaretakerCoop', 'MultiplayerSync') {
    foreach ($b in 'ue4ss\Mods', 'Mods') {
      $p = Join-Path $Dir "$b\$m\Scripts"
      if (Test-Path $p) {
        $t = Get-ChildItem $p -Filter *.lua | Sort-Object Name | ForEach-Object { $_.Name + ([IO.File]::ReadAllText($_.FullName) -replace "`r", '') }
        $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes(($t -join "`n")))
        return [BitConverter]::ToString($h, 0, 4).Replace('-', '')
      }
    }
  }
  'none'
}
$modVersion = Get-ModVersion
$exe = Join-Path $Dir 'VoyageSteam-Win64-Shipping.exe'
$gameVersion = if (Test-Path $exe) { [string](Get-Item $exe).Length } else { '0' }

# saves
$userDir = Get-ChildItem $SaveRoot -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^\d{17}$' |
  Sort-Object { (Get-ChildItem $_.FullName -Filter *.sav | Measure-Object LastWriteTime -Maximum).Maximum } -Descending | Select-Object -First 1
$sendPath = ''; $saveDir = ''
if ($userDir) { $saveDir = $userDir.FullName }
if ($Role -eq 'H') {
  Write-Host "Your IP addresses (give your friend the right one):"
  Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' } | ForEach-Object { Write-Host ("  {0}  ({1})" -f $_.IPAddress, $_.InterfaceAlias) }
  $list = @(if ($userDir) { Get-ChildItem $saveDir -Filter *.sav | Where-Object Name -match '^\d{17}_\d\.sav$' | Sort-Object LastWriteTime -Descending })
  if ($list.Count) {
    if (-not $Save) {
      Write-Host "Which save do you want to play together? Your friend receives a copy."
      foreach ($f in $list) { Write-Host ("  {0} = slot {0}, saved {1:dd MMM HH:mm}, {2:n1} MB" -f $f.BaseName.Split('_')[1], $f.LastWriteTime, ($f.Length / 1MB)) }
      $def = $list[0].BaseName.Split('_')[1]
      $Save = Read-Host "Slot number, or N to send nothing [$def]"
      if (-not $Save) { $Save = $def }
    }
    $pick = $list | Where-Object { $_.BaseName.Split('_')[1] -eq $Save } | Select-Object -First 1
    if ($pick) { $sendPath = $pick.FullName; Write-Host "Your friend will receive slot $Save. Load slot $Save in the game." }
    else { Write-Host "No save will be sent." }
  }
} else {
  if (-not $userDir) { Write-Host "[!] No save folder yet: start the game once, then run Play Coop again to receive the host's save." }
  else {
    if (-not $Receive) { $Receive = Read-Host "Receive the host's save? It goes into its own slot, nothing of yours is lost [Y/n]" }
    if ($Receive -match '^[nN]') { $saveDir = '' }
  }
}
Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.IO.Compression; using System.Net; using System.Net.Sockets; using System.Security.Cryptography; using System.Text; using System.Text.RegularExpressions; using System.Threading;
public static class CoopSave {
  // A save is a list of independent zlib chunks. The slot it belongs to is written as text inside the first one
  // ("<id>/<id>_<slot>"): it is changed so that the game of the guest saves in the guest's own slot.
  static readonly Encoding L1 = Encoding.GetEncoding(28591);
  static readonly byte[] Magic = { 0xC1, 0x83, 0x2A, 0x9E, 0x22, 0x22, 0x22, 0x22 };
  public const int Max = 256 * 1024 * 1024;
  static uint Adler(byte[] d) { uint a = 1, b = 0; foreach (byte x in d) { a = (a + x) % 65521; b = (b + a) % 65521; } return (b << 16) | a; }
  public static byte[] Rename(byte[] f, string id, string slot) {
    if (f.Length < 60) throw new IOException("not a save");
    for (int i = 0; i < 8; i++) if (f[i] != Magic[i]) throw new IOException("unknown save format");
    long csize = BitConverter.ToInt64(f, 17), usize = BitConverter.ToInt64(f, 25);
    if (f[16] != 3 || BitConverter.ToInt64(f, 33) != csize || BitConverter.ToInt64(f, 41) != usize || usize < 1 || usize > 1 << 20 || csize < 8 || 49 + csize > f.Length) throw new IOException("unknown save layout");
    var raw = new byte[usize]; int got = 0, n;
    using (var z = new DeflateStream(new MemoryStream(f, 51, (int)csize - 2), CompressionMode.Decompress)) while (got < usize && (n = z.Read(raw, got, (int)usize - got)) > 0) got += n;
    if (got != usize) throw new IOException("damaged save");
    string t = L1.GetString(raw); var m = Regex.Match(t, "(\\d{17})/\\1_(\\d)\0");
    if (!m.Success) throw new IOException("slot name not found in the save");
    byte[] name = L1.GetBytes(id + "/" + id + "_" + slot); if (name.Length != m.Length - 1) throw new IOException("bad slot name");
    Array.Copy(name, 0, raw, m.Index, name.Length);
    var ms = new MemoryStream(); ms.WriteByte(0x78); ms.WriteByte(0x9C);
    using (var z = new DeflateStream(ms, CompressionMode.Compress, true)) z.Write(raw, 0, raw.Length);
    uint ad = Adler(raw); foreach (int s in new[] { 24, 16, 8, 0 }) ms.WriteByte((byte)(ad >> s));
    byte[] c = ms.ToArray(); var o = new MemoryStream();
    o.Write(f, 0, 17); for (int k = 0; k < 2; k++) { o.Write(BitConverter.GetBytes((long)c.Length), 0, 8); o.Write(BitConverter.GetBytes(usize), 0, 8); }
    o.Write(c, 0, c.Length); o.Write(f, (int)(49 + csize), (int)(f.Length - 49 - csize)); return o.ToArray();
  }
  public static string Hash(byte[] d) { using (var h = SHA256.Create()) return BitConverter.ToString(h.ComputeHash(d)).Replace("-", ""); }
  public static byte[] Neutral(byte[] f) { return Rename(f, new string('0', 17), "0"); }
  public static byte[] Read(string p) {
    using (var s = new FileStream(p, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) { if (s.Length > Max) throw new IOException("save too big"); var b = new byte[s.Length]; int i = 0, n; while (i < b.Length && (n = s.Read(b, i, b.Length - i)) > 0) i += n; return b; }
  }
  // returns the slot that now holds the received save
  public static string Store(byte[] neutral, string hash, string dir, string backups, string memo) {
    string id = Path.GetFileName(dir), slot = null;
    foreach (var p in Directory.GetFiles(dir, id + "_?.sav")) { try { if (Hash(Neutral(Read(p))) == hash) return Path.GetFileNameWithoutExtension(p).Split('_')[1]; } catch (IOException) { } catch (InvalidDataException) { } }
    // only a slot created by this tool is ever replaced, and it is backed up first
    if (File.Exists(memo)) { string s = File.ReadAllText(memo).Trim(); if (Regex.IsMatch(s, "^\\d$")) slot = s; }
    if (slot == null) for (int i = 0; i < 10 && slot == null; i++) if (!File.Exists(Path.Combine(dir, id + "_" + i + ".sav"))) slot = i.ToString();
    if (slot == null) throw new IOException("all 10 save slots are in use: free one and try again");
    string to = Path.Combine(dir, id + "_" + slot + ".sav"), tmp = to + ".coop";
    File.WriteAllBytes(tmp, Rename(neutral, id, slot));
    if (File.Exists(to)) { Directory.CreateDirectory(backups); File.Copy(to, Path.Combine(backups, DateTime.Now.ToString("yyyyMMdd_HHmmss") + "_slot" + slot + ".sav"), true); File.Delete(to); }
    File.Move(tmp, to); File.WriteAllText(memo, slot); return slot;
  }
}
public static class CoopBridge {
  public static string Nick = "", Mod = "", Game = "", SavePath = "", SaveDir = "", GameProcess = "VoyageSteam-Win64-Shipping"; public static bool Strict = false;
  static string dir, sid, role, pass, peer = ""; static long outPos; static readonly Encoding U = new UTF8Encoding(false);
  static void Status(bool on) {
    string p = Path.Combine(dir, "coop_session.txt");
    for (int i = 0; i < 20; i++) { try { File.WriteAllText(p, sid + " " + role + " " + (on ? "1" : "0") + "\n" + peer + "\n", U); return; } catch (IOException) { Thread.Sleep(20); } }
  }
  static string F(string n) { return Path.Combine(dir, "coop_" + n + "_" + sid + ".log"); }
  static FileStream Open(string p, FileAccess a) { return new FileStream(p, FileMode.OpenOrCreate, a, FileShare.ReadWrite); }
  static string Hmac(string m) { using (var h = new HMACSHA256(U.GetBytes(pass))) return BitConverter.ToString(h.ComputeHash(U.GetBytes(m))); }
  static string ReadLine(Stream s) {
    var b = new MemoryStream(); int c;
    while ((c = s.ReadByte()) != 10) { if (c < 0 || b.Length > 400) throw new IOException("handshake interrupted"); b.WriteByte((byte)c); }
    return U.GetString(b.ToArray());
  }
  static void WriteLine(Stream s, string l) { var b = U.GetBytes(l + "\n"); s.Write(b, 0, b.Length); }
  static bool Handshake(Stream s) {
    var r = new byte[16]; using (var g = RandomNumberGenerator.Create()) g.GetBytes(r);
    string mine = BitConverter.ToString(r); WriteLine(s, "COOP2 " + role + " " + mine);
    string[] h = ReadLine(s).Split(' ');
    if (h.Length == 3 && h[0] != "COOP2" && h[0].StartsWith("COOP")) { Console.WriteLine("[!] Your friend has a different version of the mod: install the same one on both PCs"); return false; }
    if (h.Length != 3 || h[0] != "COOP2" || h[1] == role) { Console.WriteLine("[!] Both players chose the same role: one hosts, the other joins"); return false; }
    WriteLine(s, Hmac(role + mine + h[2]));
    string a; try { a = ReadLine(s); } catch (IOException) { a = ""; }
    if (a != Hmac(h[1] + h[2] + mine)) { Console.WriteLine("[!] Wrong password"); return false; }
    return true;
  }
  static bool Hello(Stream s) {
    WriteLine(s, "INFO " + Mod + " " + Game + " " + Convert.ToBase64String(U.GetBytes(Nick)));
    string[] i = ReadLine(s).Split(' '); if (i.Length != 4 || i[0] != "INFO") return false;
    if (i[1] != Mod) { Console.WriteLine("[!] DIFFERENT MOD VERSIONS (you " + Mod + ", your friend " + i[1] + "): install the same version on both PCs"); return false; }
    if (i[2] != Game && i[2] != "0" && Game != "0") {
      if (Strict) { Console.WriteLine("[!] DIFFERENT GAME VERSIONS (you " + Game + ", your friend " + i[2] + "): update the game on both PCs"); return false; }
      Console.WriteLine("[!] Your game versions look different: if something is out of sync, update both games");
    }
    string n = Regex.Replace(U.GetString(Convert.FromBase64String(i[3])), "[^\\p{L}\\p{N} _.\\-]", ""); peer = n.Length > 20 ? n.Substring(0, 20) : n;
    return true;
  }
  static bool Playing() { return Process.GetProcessesByName(GameProcess).Length > 0; }
  static void SendSave(Stream s) {
    byte[] d = null; string h = "";
    if (SavePath != "") { try { d = CoopSave.Neutral(CoopSave.Read(SavePath)); h = CoopSave.Hash(d); } catch (Exception e) { d = null; Console.WriteLine("[save] not sent: " + e.Message); } }
    WriteLine(s, d == null ? "NOSAVE" : "SAVE " + d.Length + " " + h);
    if (ReadLine(s) != "GET" || d == null) return;
    Console.WriteLine("[save] sending " + (d.Length / 1024) + " KB...");
    for (int i = 0; i < d.Length; i += 32768) s.Write(d, i, Math.Min(32768, d.Length - i));
    Console.WriteLine("[save] " + ReadLine(s));
  }
  static void ReceiveSave(Stream s) {
    string[] l = ReadLine(s).Split(' '); int len;
    if (l.Length != 3 || l[0] != "SAVE" || !int.TryParse(l[1], out len) || len < 60 || len > CoopSave.Max || SaveDir == "") { WriteLine(s, "SKIP"); return; }
    // the game already running has its world in memory: replacing the file now would be useless or harmful
    if (Playing()) { WriteLine(s, "SKIP"); Console.WriteLine("[save] game already open: save not updated"); return; }
    WriteLine(s, "GET"); var d = new byte[len]; int got = 0, n;
    while (got < len) { if ((n = s.Read(d, got, Math.Min(65536, len - got))) <= 0) throw new IOException("save transfer interrupted"); got += n; }
    string r;
    if (CoopSave.Hash(d) != l[2]) { r = "the received save is damaged"; Console.WriteLine("[!] " + r); }
    else try {
      string slot = CoopSave.Store(d, l[2], SaveDir, Path.Combine(dir, "coop_backups"), Path.Combine(dir, "coop_slot.txt"));
      Console.WriteLine("[save] ready: start the game and load SLOT " + slot); r = "your friend has the save, in slot " + slot;
    } catch (Exception e) { Console.WriteLine("[!] Save not stored: " + e.Message); r = "your friend could not store the save"; }
    WriteLine(s, r);
  }
  static void Session(TcpClient c) {
    c.NoDelay = true; var s = c.GetStream(); s.ReadTimeout = 8000; s.WriteTimeout = 8000;
    if (!Handshake(s) || !Hello(s)) { Thread.Sleep(3000); return; }
    s.ReadTimeout = 30000; s.WriteTimeout = 30000; if (role == "H") SendSave(s); else ReceiveSave(s); s.ReadTimeout = 8000; s.WriteTimeout = 8000;
    outPos = new FileInfo(F("out")).Length; Status(true); Console.WriteLine("[ONLINE] connected to " + peer + " (" + c.Client.RemoteEndPoint + ")");
    bool dead = false;
    var t = new Thread(() => { try {
        using (var f = Open(F("in"), FileAccess.Write)) { f.Seek(0, SeekOrigin.End); var b = new byte[65536]; var line = new MemoryStream(); int n;
          while (!dead && (n = s.Read(b, 0, b.Length)) > 0) {
            for (int i = 0; i < n; i++) {
              if (b[i] != 10) { line.WriteByte(b[i]); if (line.Length > 65536) throw new IOException("line too long"); continue; }
              if (line.Length > 0) { line.WriteByte(10); line.WriteTo(f); } // empty line = heartbeat
              line.SetLength(0);
            }
            f.Flush();
          } }
      } catch (Exception e) { if (!dead) Console.WriteLine("[network] " + e.Message); } dead = true; });
    t.IsBackground = true; t.Start();
    try {
      using (var f = Open(F("out"), FileAccess.Read)) { var b = new byte[65536]; DateTime last = DateTime.UtcNow;
        while (!dead) {
          f.Seek(outPos, SeekOrigin.Begin); int n = f.Read(b, 0, b.Length);
          while (n > 0 && b[n - 1] != 10) n--; // complete lines only
          if (n > 0) { s.Write(b, 0, n); outPos += n; last = DateTime.UtcNow; }
          else { if ((DateTime.UtcNow - last).TotalSeconds > 2) { s.WriteByte(10); last = DateTime.UtcNow; } Thread.Sleep(8); }
        } }
    } catch (Exception e) { Console.WriteLine("[network] " + e.Message); }
    dead = true; c.Close(); t.Join(2000);
  }
  public static void Run(string r, string ip, int port, string p, string d) {
    role = r; pass = p; dir = d; sid = DateTime.UtcNow.Ticks.ToString();
    // one bridge per folder, and the port is opened BEFORE touching the files of a running session
    FileStream lk; try { lk = new FileStream(Path.Combine(dir, "coop_bridge.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None); }
    catch (IOException) { Console.WriteLine("[!] Play Coop is already running: use that window, or close it and try again."); return; }
    TcpListener l = null; if (role == "H") {
      l = new TcpListener(IPAddress.Any, port);
      try { l.Start(1); } catch (SocketException) { Console.WriteLine("[!] TCP port " + port + " is already in use: close the other Play Coop window and try again."); lk.Close(); return; } }
    foreach (var f in Directory.GetFiles(dir, "coop_*_*.log")) { try { File.Delete(f); } catch (IOException) { } }
    Open(F("out"), FileAccess.Write).Close(); Open(F("in"), FileAccess.Write).Close(); Status(false);
    if (l != null) { Console.WriteLine("Waiting for your friend on TCP port " + port + "..."); }
    while (true) {
      GC.KeepAlive(lk);
      try {
        TcpClient c; if (l != null) c = l.AcceptTcpClient(); else { Console.WriteLine("Connecting to " + ip + "..."); c = new TcpClient(); c.Connect(ip, port); }
        using (c) Session(c);
      } catch (Exception e) { Console.WriteLine("[network] " + e.Message); }
      Status(false); Console.WriteLine("[OFFLINE]"); Thread.Sleep(1500);
    }

  }
}
"@
Write-Host "Wait for [ONLINE], then start the game and load the shared save (never New game). Keep this window open."
[CoopBridge]::Nick = $Name; [CoopBridge]::Mod = $modVersion; [CoopBridge]::Game = $gameVersion; [CoopBridge]::SavePath = $sendPath; [CoopBridge]::SaveDir = $saveDir; [CoopBridge]::Strict = [bool]$Strict
[CoopBridge]::Run($Role, $Ip, $Port, $Password, $Dir)
