# GuildChat

An ArcheAge Classic addon that records guild chat to a file, only while your character is in the selected guild.

## Install

1. Install [ChatBus](https://github.com/Madpeterz/ChatBus). Without it nothing is recorded.
2. Copy the `GuildChat` folder into `Documents/AAClassic/Addon/`.
3. Add the line `GuildChat` to `Addon/addons.txt` and restart the game.

## Selecting the guild

The default is `Tell No Tales`. To change it, either:

- click the addon's settings cog in game to switch to your current character's guild, or
- edit the name in `guild.txt`, then reload the addons:

```
{
    guild = "Tell No Tales",
}
```

Changing the guild either way clears the chat log.

If your character is not in the selected guild, a warning appears in chat after loading and no messages are recorded.

## Output

`.data/chatlog.dat` holds the last 25 messages, oldest first. `time` is unix time in seconds, stored as text:

```
{
    {
        time = "1766600000",
        speaker = "Name",
        message = "hello",
    },
}
```
