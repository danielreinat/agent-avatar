-module(agent_avatar_wx).
-include_lib("wx/include/wx.hrl").
-export([avatar_style/0, transparent_background/0]).

avatar_style() ->
  ?wxSTAY_ON_TOP bor ?wxFRAME_NO_TASKBAR bor ?wxBORDER_NONE bor ?wxFRAME_SHAPED.

transparent_background() ->
  ?wxBG_STYLE_TRANSPARENT.
