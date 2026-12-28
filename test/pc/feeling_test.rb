class FeelingTest < Picotest::Test
  def test_each_face_has_a_sentence_that_chooses_it
    {
      "その資料は二枚目の紙にあるよ" => "neutral",
      "遊びに来てくれてありがとうね" => "smile",
      "やったー、みんなで勝った！" => "joy",
      "えっ、もう全部食べたの！？" => "surprised",
      "会えなくなるなんてさみしいよ" => "sad",
      "勝手にいじらないでって言ったでしょ！" => "angry"
    }.each { |text, face| assert_equal face, StackchanFeeling.choose(text) }
  end

  def test_a_sentence_it_is_not_sure_of_has_no_face
    assert_nil StackchanFeeling.choose("ｶﾞｸﾌﾞﾙ")
    assert_nil StackchanFeeling.choose("")
    assert_nil StackchanFeeling.choose(" 　\n")
  end
end
