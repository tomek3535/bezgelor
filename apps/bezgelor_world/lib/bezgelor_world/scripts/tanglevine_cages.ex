defmodule BezgelorWorld.Scripts.TanglevineCages do
  @moduledoc """
  The Tanglevine Cages (38508) of Tanglevine Village in Farside's Bio-Dome 4 ("Explorer Extraction", Exile Quest2 7732;
  "Blown Cover", Dominion 7733): what the opening of one does, as a recording of the Dominion quest on the retail servers
  shows it ([FlamingGnats 31](https://www.youtube.com/watch?v=5VBcHQuKVWI&t=3492), 58:12 to 58:42;
  [32](https://www.youtube.com/watch?v=mm8JomJ9FDI&t=27), 0:27 to 1:06). The credit is the general rules'.

    * **The cage** opens its door and stays so. The client draws that by itself (Creature2 38508's first animation priority
      reads the cage's bit of the step), as long as it has the unit (`Zone.PlayerQuests.kept_when_used?/1`).
    * **The explorer** stands in the shut cage for every player who still has it to open (`prerequisite_id` and
      `checklist_of` in `designed_scenery.json`). Once it is open, one the player alone sees stands in its place, thanks them
      about a second after the door and runs off.
    * **The lines**: a Chua has one of its own, heard from all three Chua of the recording; the others have one of a run
      of six, of which the recording has four.

  Not filmed is how the explorer leaves. Derived: the Jabbithole archive saw single ones on the line straight out of five
  of the doors, 2 to 4 m away, and two farther ones 10 and 25 m out, so they run that way; the ground is clear there for
  24 m at all twelve. Designed: the pace, and where they vanish (docs/design/designed-values.md, Quests).
  """
  use BezgelorWorld.Script, map: 1421

  alias BezgelorData.Terrain
  alias BezgelorWorld.Script.Context

  @cage 38_508
  # Each quest's explorers.
  @explorers %{7732 => [38_494, 38_495, 38_496], 7733 => [38_497, 38_498, 38_499]}
  # QuestState: accepted, and achieved (the eighth cage is counted before this hears of it).
  @open [1, 2]

  @chua 38_497
  # LocalizedText.
  @chua_lines [368_845]
  @lines [368_831, 368_833, 368_835, 368_840, 368_841, 368_844]

  # The line comes 0.7 to 1.3 s after the door, and 1.1 s after it the explorer is still inside.
  @thanks_ms 700
  @run_ms 1_500
  @run_speed 8.0
  @run_metres 20
  # A point of the way every so many metres, on the ground of the map unless that is not what one stands on there.
  @stride 5
  @step 2.0

  @impl true
  def on_activate(%{guid: player}, %{creature_id: @cage, guid: guid} = cage, kind, ctx)
      when kind in [:activate, :plain] do
    with %{} = caged <- caged(ctx, player, cage),
         do: free({:freed, player, guid}, player, cage, caged)
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @impl true
  def on_timer({:thanks, tag}, lines, _ctx),
    do: [{:say, {:spawned, tag}, for(id <- lines, do: {:text_id, id})}]

  def on_timer({:run, tag}, way, _ctx),
    do: [
      {:move_path, {:spawned, tag}, way, @run_speed},
      {:timer, {:gone, tag}, round(1_000 * @run_metres / @run_speed)}
    ]

  def on_timer({:gone, tag}, _data, _ctx), do: [{:despawn, {:spawned, tag}}]
  def on_timer(_name, _data, _ctx), do: :ok

  # -- helpers -------------------------------------------------------------------------------------

  # The explorer of the player's side in the cage.
  defp caged(ctx, player, %{position: position}) do
    theirs =
      for {quest, explorers} <- @explorers,
          Context.quest_state(ctx, player, quest) in @open,
          id <- explorers,
          do: id

    Enum.find(
      Context.creatures_in_range(ctx, position, 1.5),
      &(&1.creature_id in theirs and &1.only_for == nil)
    ) || :ok
  end

  # (the one of the zone's own goes from the player's view by its gate, as the cage is counted)
  defp free(tag, player, cage, caged) do
    {yaw, _, _} = cage.rotation

    [
      {:spawn, caged.creature_id, caged.position,
       %{
         tag: tag,
         only_for: player,
         yaw: yaw,
         display_info: caged.display_info,
         faction: caged.faction,
         level: caged.level
       }},
      {:set_flags, {:spawned, tag}, %{passive: true, invulnerable: true}},
      {:timer, {:thanks, tag}, @thanks_ms,
       if(caged.creature_id == @chua, do: @chua_lines, else: @lines)},
      {:timer, {:run, tag}, @run_ms, way_out(caged.position, yaw)}
    ]
  end

  # Straight out of the door.
  defp way_out({x, y, z}, yaw) do
    {way, _} =
      Enum.map_reduce(@stride..@run_metres//@stride, y, fn metres, last ->
        {tx, tz} = {x - metres * :math.sin(yaw), z - metres * :math.cos(yaw)}
        floor = floor_at(tx, tz, last)
        {{tx, floor, tz}, floor}
      end)

    way
  end

  defp floor_at(x, z, last) do
    case Terrain.height_at(1421, x, z) do
      h when is_number(h) and abs(h - last) < @step -> h * 1.0
      _ -> last
    end
  end
end
