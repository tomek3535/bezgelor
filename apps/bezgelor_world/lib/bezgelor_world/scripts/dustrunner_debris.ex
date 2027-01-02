defmodule BezgelorWorld.Scripts.DustrunnerDebris do
  @moduledoc """
  The Dustrunner Debris (27950) of "Into the Void" (Farside; Exile Quest2 6178, Dominion 6516): the traps the bandits left in
  it. Two recordings of the quest on the retail servers show twelve searches from the cast to the end
  ([Kirsti, 2015](https://www.youtube.com/watch?v=0TpuU-roO4M&t=1542), 25:42 to 29:10;
  [Mota, 2014](https://www.youtube.com/watch?v=87C_Bv4FK5A&t=216), 3:36 to 5:20). The wreckage lies alone in the snow until it is
  searched; then, half a second to a second later, it springs one of four traps, or none. The client's tables have four units
  for them, and the Jabbithole archive saw each at exact places round the wreckage:

    * `:mine` - a Mine Explosive Trap (28306) on it: Spell4 32913, a 3 s cast, 12 m, 40 % of the health. Seen once.
    * `:flamethrower` - a Flamethrower Trap (28310) on it that burns at the player for 5 s: 32914, 8 m ahead, 10 % every half
      second. Seen four times.
    * `:ring` - five Multi-Explosive Traps (28309) 12 m round it: 32915, a 2 s cast, 6 m, 75 %. Nobody in the middle is hurt.
      Seen three times.
    * `:mine_and_flamethrowers` - one of those on it, and five Exploding Flamethrower Traps (28322) 10 m round it, which look
      at it first and turn to the left, two turns in the 5 s they burn: 32917, 5 m ahead, 40 % every half second. Seen three times.

  Which one comes is drawn as often as the recordings have it (`chances/0`). The flamethrowers burn as they appear, though their
  spells have a cast time. The traps are there for everybody, as what a spell hits is. The credit is the general rules'.
  """
  use BezgelorWorld.Script, map: 1421

  alias BezgelorWorld.Script.Context

  @debris 27_950
  @chances List.duplicate(:flamethrower, 4) ++
             List.duplicate(:ring, 3) ++
             List.duplicate(:mine_and_flamethrowers, 3) ++ [:mine, nil]

  # The search's end to the trap: 0.5 to 0.8 s in the recordings, with the client's time to draw a new unit in it.
  @spring_ms 500

  @mine %{unit: 28_306, spell: 32_913, gone_ms: 3_500, cast: []}
  @small_mine %{unit: 28_309, spell: 32_915, gone_ms: 2_500, cast: []}
  # (the recording's flames are out 5.2 s after they start, and the unit is gone within the second)
  @flamethrower %{unit: 28_310, spell: 32_914, gone_ms: 5_750, cast: [instant: true]}
  @turning %{unit: 28_322, spell: 32_917, gone_ms: 5_750, cast: [instant: true, turning: true]}

  @ring_metres 12.0
  @turning_metres 10.0
  # The places of a ring, seen from above: the first is at -z, and the others follow a fifth of a circle apart.
  @places for n <- 0..4, do: n * 2 * :math.pi() / 5

  # A step of the turn is short, as a flame's hit area looks where the server has its unit look.
  @turn_ms 100
  @turn_steps 50
  @turn_step 4 * :math.pi() / @turn_steps

  @inert %{passive: true, stationary: true, invulnerable: true, untargetable: true}

  @doc "The traps of the twelve searches seen, `nil` for the one that sprang none: a search draws one of them."
  @spec chances() :: [atom()]
  def chances, do: @chances

  @impl true
  def on_activate(%{guid: player}, %{creature_id: @debris} = debris, kind, _ctx)
      when kind in [:activate, :plain],
      do: [
        {:timer, {:spring, debris.guid, player}, @spring_ms,
         {Enum.random(@chances), debris.position}}
      ]

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @impl true
  def on_timer({:spring, debris, player}, {trap, position}, ctx),
    do: spring(trap, {debris, player}, position, Context.player(ctx, player))

  def on_timer({:turn, tag, _n}, _data, _ctx),
    do: [{:turn, {:spawned, tag}, @turn_step, @turn_ms}]

  def on_timer({:gone, tag}, _data, _ctx), do: [{:despawn, {:spawned, tag}}]
  def on_timer(_name, _data, _ctx), do: :ok

  # -- helpers -------------------------------------------------------------------------------------

  # (who has left the zone meanwhile springs nothing)
  defp spring(nil, _at, _position, _player), do: :ok
  defp spring(_trap, _at, _position, nil), do: :ok
  defp spring(:mine, at, position, _player), do: lay(@mine, at, [{position, 0.0}])

  defp spring(:flamethrower, at, position, player),
    do: lay(@flamethrower, at, [{position, yaw(position, player.position)}])

  defp spring(:ring, at, position, _player),
    do: lay(@small_mine, at, for(place <- ring(position, @ring_metres), do: {place, 0.0}))

  defp spring(:mine_and_flamethrowers, at, position, _player) do
    lay(@small_mine, at, [{position, 0.0}]) ++
      lay(
        @turning,
        at,
        for(place <- ring(position, @turning_metres), do: {place, yaw(place, position)})
      ) ++
      for(n <- 0..(@turn_steps - 1), do: {:timer, {:turn, tag(@turning, at), n}, n * @turn_ms})
  end

  defp lay(trap, at, places) do
    tag = tag(trap, at)

    for(
      {place, yaw} <- places,
      do: {:spawn, trap.unit, place, %{tag: tag, yaw: yaw, ground: true}}
    ) ++
      [
        {:set_flags, {:spawned, tag}, @inert},
        {:cast, {:spawned, tag}, trap.spell, nil, trap.cast},
        {:timer, {:gone, tag}, trap.gone_ms}
      ]
  end

  defp tag(trap, {debris, player}), do: {:trap, trap.unit, debris, player}

  defp ring({x, y, z}, metres),
    do:
      for(angle <- @places, do: {x - metres * :math.sin(angle), y, z - metres * :math.cos(angle)})

  # (the client's yaw: atan2(-dx, -dz))
  defp yaw({ax, _, az}, {bx, _, bz}), do: :math.atan2(ax - bx, az - bz)
end
