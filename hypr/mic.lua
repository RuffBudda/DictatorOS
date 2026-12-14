-- Unmute the built-in mic at every login (it kept coming back muted).
-- See ~/dotfiles/bin/mic-unmute.
o.exec_on_start(os.getenv("HOME") .. "/dotfiles/bin/mic-unmute")
