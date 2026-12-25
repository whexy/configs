{ pkgs }:

# Agent-facing transcription CLI: segment-timed text from wetype-asr by
# default, or whisper-1 word timestamps annotated (pauses, fillers,
# stumbles) so an agent can propose video cuts from the transcript. ffmpeg
# is bound onto PATH because the tool shells out to it for probing,
# extraction, chunking, and silence detection, and not every host has it
# installed.
let
  # Copied in at install, so editing the skill leaves the build's source
  # unchanged.
  agentSkills = pkgs.runCommand "transcribe-skills" { } ''
    mkdir -p $out/share
    cp -r ${./skills} $out/share/skills
  '';
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "transcribe";
  version = "1.0.0";
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.difference ./. ./skills;
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];
  installPhase = ''
    runHook preInstall
    install -Dm644 transcribe.py $out/lib/transcribe/transcribe.py
    makeWrapper ${pkgs.python3}/bin/python3 $out/bin/transcribe \
      --add-flags "$out/lib/transcribe/transcribe.py" \
      --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.ffmpeg ]}
    mkdir -p $out/share
    cp -r ${agentSkills}/share/skills $out/share/skills
    runHook postInstall
  '';

  passthru = { inherit agentSkills; };

  meta = {
    description = "Transcripts for agents: WeType segments by default, whisper-1 word timing for video cutting";
    mainProgram = "transcribe";
    platforms = pkgs.lib.platforms.unix;
  };
}
