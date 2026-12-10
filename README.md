# Moonlight PC (MasterShogo's Version)

This is one of very many forks of Moonlight. This fork is off of Nonary's version of the original Moonlight application.

[Moonlight (Nonary's version)](https://github.com/Nonary/moonlight-qt)

[Moonlight (Original)](https://github.com/moonlight-stream/moonlight-qt).

This program, along with Sunshine, Apollo, and Vibepollo, are some of my favorite pieces of software because they enable us to have good device-to-device streaming entirely within our own homes with incredible quality and performance, and I am extremely happy to have the output of their work. Nonary's version is particularly special because of the incredible amount of work he has put into making it performant. At this point, we basically have a variable refresh rate (VRR) streaming application with low enough latency and high enough quality to make it functional for me to use as a work device to remote into my machines all day. It is almost indistinguishable from a native display. And pair with Vibepollo, Nonary's fork of Sunshine/Apollo, setting up a host to work with virtual displays and high performance options is very easy now.

**Why does this fork exist?**

There are two things I want out of Moonlight that aren't there yet, and so this build is entirely to meet my needs in work, gaming, and general computer use. That said, I am not opposed to putting other capabilities into it, but this is my focus:

1.) Better performance in the GUI. Moonlight's GUI is written in QT, which is fairly quick. However, exactly how QT renders its GUI affects its performance, and I have struggled with it lagging when performing simple actions like resizing the window and transitioning between panels. There have also been some bugs in the GUI. Besides fixing some bugs and adjusting the way things are laid out just a bit, the GUI is able to render faster now by letting you choose DX12 as a rendering backend in the global settings. This is not enabled by default yet (or at least it shouldn't be!), but if you enable it and restart the application, it should be a lot smoother. OpenGL is also an option that on my machine is still smoother than DX11, which is the default. There are also settings to override the refresh rate of the GUI rendering itself, which can affect certain VRR displays that don't handle applications rendering at certain rates while in VRR mode. Be warned, if you let it run unconstrained it will use more resources when the GUI is present. Although it does not render when the GUI is not present, so that isn't a concern once you start streaming.
    
2.) Settings profiles. I use this tool with several machines. And depending on the host and the circumstances I am in, I often have to change settings for a given host. This is just like any other remote desktop utility, except that other utilities let you changes settings on a per-host basis. All I have done here is let every host you connect to have its own settings panel, and there are additionally default settings. Settings that are truly global remain in their current place in the global settings panel. Changing settings while multiple instances of Moonlight is up is also handled gracefully, by each instance being aware of the settings and letting the user choose what to do when it discovers that another instance has changed the settings underneath it. Therefore there shouldn't ever be an indeterminant state in these events.


My version is just the beginnings of what will probably be a newly named program with a different GUI. But right now I am just continuing to adjust my changes, integrate improvements from upstream, and get it pretty much how I like it. And while upstream Moonlight supports multiple platforms, mine only supports Windows x64, although Windows ARM64 should work and the installer is built for that as well. I just cannot test it without any hardware. I may support MacOS at some point in the future, while on iPad I currently use VoidLink Extreme, which I find to be exceptional for iPad use.


Full disclosure, I am a professional software developer and I care deeply for high quality software, but I did not write most of my changes as I don't have much time to put into this project. AI has enabled me to make a custom version of the software that I love, and I want to use good development principles for this, but just not put in the time to actually write the code. Therefore, most of the code I have added and changed is from GPT/Codex.
