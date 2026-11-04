# Label Reader: Claude Code agent loop

1. Put these files in an empty folder (this will be your iOS project).
2. `git init && git checkout -b agent-build`
3. Install Xcode and Claude Code (`claude` must work in your terminal).
4. `./loop.sh`

The loop runs Claude Code repeatedly with PROMPT.md. Each run does one task,
builds, tests, updates PROGRESS.md, and commits. It stops when a file named
DONE appears, or after 60 runs (edit MAX in loop.sh).

Check PROGRESS.md for "Blocked: needs human" items (signing, API proxy URL,
real-device testing).
